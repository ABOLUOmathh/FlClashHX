import Darwin
import NetworkExtension

/// What the app last applied, which a start from Settings runs without it.
struct TunnelSnapshot {
  let revision: Int
  let apply: [String: Any]
  let tun: [String: Any]
  let mtu: Int
  let ipv6: Bool
  let patches: [[String: Any]]

  init?(_ file: URL) {
    guard let data = try? Data(contentsOf: file),
      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      json["version"] as? Int == 1,
      let revision = json["revision"] as? Int,
      let apply = json["apply"] as? [String: Any],
      let tun = json["tun"] as? [String: Any],
      let mtu = tun["mtu"] as? Int,
      let ipv6 = tun["ipv6"] as? Bool
    else { return nil }
    self.revision = revision
    self.apply = apply
    self.tun = tun
    self.mtu = mtu
    self.ipv6 = ipv6
    patches = json["patches"] as? [[String: Any]] ?? []
  }
}

final class PacketTunnelProvider: NEPacketTunnelProvider {
  private static let address = "172.19.0.1"
  private static let dns = "172.19.0.2"
  private static let address6 = "fdfe:dcba:9876::1"
  private static let applyTimeout: TimeInterval = 200

  private var core: TunnelCore?
  private let memory = MemoryWatch()

  private var home: URL? { SharedAccess.container?.appendingPathComponent("home") }
  private var running: URL? { home?.appendingPathComponent("ios/running.json") }
  private var lastFailure: URL? { home?.appendingPathComponent("ios/last_failure.json") }

  override func startTunnel(
    options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void
  ) {
    TunnelLog.write("---- tunnel start pid=\(getpid()) version=\(Self.version) commit=\(Self.commit)")
    Task {
      do {
        try await run()
        TunnelLog.write("tunnel up")
        completionHandler(nil)
        memory.tunnelUp()
      } catch {
        TunnelLog.write("start failed: \(error)")
        if let failure = error as? TunnelFailure { leave(failure.code) }
        completionHandler(error)
        exitSoon()
      }
    }
  }

  override func stopTunnel(
    with reason: NEProviderStopReason, completionHandler: @escaping () -> Void
  ) {
    TunnelLog.write("stop reason=\(reason.rawValue)")
    Task {
      if let core { try? await core.call("engine.stop", [:], timeout: 3) }
      concord_listen_stop()
      if let running { try? FileManager.default.removeItem(at: running) }
      memory.stop()
      TunnelLog.write("stopped, exiting")
      completionHandler()
      exitSoon()
    }
  }

  /// Written before the system hears of the failure, so the app finds it when the VPN drops.
  private func leave(_ code: String) {
    guard let lastFailure else { return }
    let record = ["code": code, "at": ISO8601DateFormatter().string(from: Date())]
    try? FileManager.default.createDirectory(
      at: lastFailure.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? JSONSerialization.data(withJSONObject: record).write(to: lastFailure, options: .atomic)
  }

  /// A core left in this process would hold the next start back.
  private func exitSoon() {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { exit(0) }
  }

  private func run() async throws {
    guard let home else { throw TunnelFailure("no_app_group", "the app group is not available") }
    if let lastFailure { try? FileManager.default.removeItem(at: lastFailure) }
    var options = ConcordIosOptions()
    let limit = MemoryLimit.raise()
    TunnelLog.write(
      "limit requested=\(MemoryLimit.requestedMiB) result=\(limit.result) readBack=\(limit.readBack)")
    if limit.readBack >= 100 {
      options.memory_limit = UInt64(limit.readBack - 16) << 20
      options.memory_safety_margin = 8 << 20
    }
    options.mitm = 1
    guard concord_start(&options) == 0 else { throw TunnelFailure("core_start", "concord_start failed") }
    let budget = options.memory_limit == 0 ? "default" : "\(options.memory_limit >> 20)"
    TunnelLog.write("mitm on budgetMiB=\(budget)")
    writeIdentity()
    memory.start { level in concord_memory_pressure(level) }
    ScriptNotifications.watch()

    let core = TunnelCore()
    try core.open()
    self.core = core
    try await step(core, "core.hello", code: "core_start", [
      "protocol": ["min": 1, "max": 1],
      "client": ["name": "flclashhx-tunnel", "version": Self.version],
    ])
    try await step(core, "core.init", code: "core_start", ["home": home.path])

    guard let snapshot = TunnelSnapshot(home.appendingPathComponent("ios/tunnel.json")) else {
      throw TunnelFailure("no_snapshot", "no tunnel snapshot: start the VPN from the app once")
    }
    TunnelLog.write("snapshot revision=\(snapshot.revision) patches=\(snapshot.patches.count)")
    try await step(
      core, "config.apply", code: "apply", snapshot.apply, timeout: Self.applyTimeout)
    for patch in snapshot.patches {
      try await step(core, "config.patch", code: "apply", patch)
    }

    do {
      try await setTunnelNetworkSettings(Self.settings(snapshot))
    } catch {
      throw TunnelFailure("network", "setTunnelNetworkSettings failed: \(error)")
    }
    guard let fd = TunnelFD.find() else {
      throw TunnelFailure("fd", "utun not found in \(TunnelFD.scanned)")
    }
    let handle = concord_adopt_fd(fd)
    guard handle != 0 else { throw TunnelFailure("fd", "concord_adopt_fd returned 0") }
    var addresses = ["\(Self.address)/30"]
    if snapshot.ipv6 { addresses.append("\(Self.address6)/126") }
    try await step(core, "tun.start", code: "fd", [
      "source": ["kind": "inherited", "handle": handle],
      "mtu": snapshot.mtu,
      "address": addresses,
      "dns": [Self.dns],
    ])
    try await step(core, "engine.start", code: "core_start", [:])

    try listen()
    try writeRunning(snapshot)
  }

  private func listen() throws {
    guard let socket = SharedAccess.socketPath else {
      throw TunnelFailure("listen", "the socket path is missing or too long")
    }
    let token: String
    do {
      token = try SharedAccess.token()
    } catch {
      throw TunnelFailure("listen", "no token: \(error)")
    }
    let status = concord_listen(socket, token)
    guard status == 0 else { throw TunnelFailure("listen", "concord_listen returned \(status)") }
    TunnelLog.write("listening for the app")
  }

  /// The app compares the group the tunnel was signed with against its own.
  private func writeIdentity() {
    let identity = AppIdentity.current
    TunnelLog.write("app identity \(identity)")
    guard let file = home?.appendingPathComponent("ios/identity.json") else { return }
    try? FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    let record: [String: Any] = ["app_group": identity.appGroup, "derived": identity.derived]
    try? JSONSerialization.data(withJSONObject: record).write(to: file, options: .atomic)
  }

  private func writeRunning(_ snapshot: TunnelSnapshot) throws {
    guard let running else { return }
    let record: [String: Any] = [
      "revision": snapshot.revision, "tun": snapshot.tun, "commit": Self.commit,
    ]
    let data = try JSONSerialization.data(withJSONObject: record)
    try data.write(to: running, options: .atomic)
  }

  private static func settings(_ snapshot: TunnelSnapshot) -> NEPacketTunnelNetworkSettings {
    let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
    let ipv4 = NEIPv4Settings(addresses: [address], subnetMasks: ["255.255.255.252"])
    ipv4.includedRoutes = [NEIPv4Route.default()]
    settings.ipv4Settings = ipv4
    if snapshot.ipv6 {
      let ipv6 = NEIPv6Settings(addresses: [address6], networkPrefixLengths: [126])
      ipv6.includedRoutes = [NEIPv6Route.default()]
      settings.ipv6Settings = ipv6
    }
    settings.dnsSettings = NEDNSSettings(servers: [dns])
    settings.mtu = NSNumber(value: snapshot.mtu)
    return settings
  }

  private static var version: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
  }

  private static var commit: String {
    Bundle.main.object(forInfoDictionaryKey: "FlClashHXCommit") as? String ?? ""
  }

  private func step(
    _ core: TunnelCore, _ method: String, code: String, _ params: [String: Any],
    timeout: TimeInterval = 30
  ) async throws {
    do {
      try await core.call(method, params, timeout: timeout)
      TunnelLog.write("\(method) ok")
    } catch {
      throw TunnelFailure(code, "\(method) failed: \(error)")
    }
  }
}
