import Flutter
import NetworkExtension

/// The app's VPN through NETunnelProviderManager: made on the first start,
/// started and stopped on request, its status pushed to Dart as it changes.
final class TunnelPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  /// The packet tunnel this install carries: a resigning tool renames it with the app.
  static let tunnelExtension: Bundle? = {
    let plugIns = Bundle.main.builtInPlugInsURL
    return (try? FileManager.default.contentsOfDirectory(
      at: plugIns ?? URL(fileURLWithPath: "/"), includingPropertiesForKeys: nil))?
      .filter { $0.pathExtension == "appex" }
      .compactMap(Bundle.init(url:))
      .first {
        ($0.object(forInfoDictionaryKey: "NSExtension") as? [String: Any])?[
          "NSExtensionPointIdentifier"] as? String == "com.apple.networkextension.packet-tunnel"
      }
  }()

  static let providerBundle =
    tunnelExtension?.bundleIdentifier ?? "\(Bundle.main.bundleIdentifier ?? "").tunnel"

  /// The group the tunnel picks from its own signature, by the app's rules.
  static var tunnelGroup: String? {
    guard let binary = tunnelExtension?.executableURL,
      let data = try? Data(contentsOf: binary, options: .alwaysMapped),
      let groups = AppIdentity.signedGroups(in: data)
    else { return nil }
    return AppIdentity.resolve(
      groups: groups, keychainGroups: nil, bundleID: providerBundle,
      opens: { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil }
    ).appGroup
  }

  private var sink: FlutterEventSink?
  private var observers: [NSObjectProtocol] = []
  /// Kept loaded: a connection posts its status changes only while its manager lives.
  private var manager: NETunnelProviderManager?

  static func register(with registrar: FlutterPluginRegistrar) {
    let plugin = TunnelPlugin()
    let methods = FlutterMethodChannel(
      name: "com.follow.clashhx/tunnel", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(plugin, channel: methods)
    FlutterEventChannel(
      name: "com.follow.clashhx/tunnel/status", binaryMessenger: registrar.messenger()
    ).setStreamHandler(plugin)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "start":
      start(onDemand: Self.flag(call, "onDemand"), result)
    case "setOnDemand":
      setOnDemand(Self.flag(call, "on"), result)
    case "stop":
      stop(result)
    case "status":
      load(creating: false) { manager, _ in
        result(Self.name(of: manager?.connection.status ?? .disconnected))
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private static func flag(_ call: FlutterMethodCall, _ key: String) -> Bool {
    (call.arguments as? [String: Any])?[key] as? Bool ?? false
  }

  /// A stop in the app holds until the next start, so the system must not connect again.
  private func stop(_ result: @escaping FlutterResult) {
    load(creating: false) { manager, error in
      if let error {
        result(Self.failure("stop_failed", error))
        return
      }
      guard let manager, manager.isOnDemandEnabled else {
        manager?.connection.stopVPNTunnel()
        result(nil)
        return
      }
      manager.isOnDemandEnabled = false
      manager.saveToPreferences { error in
        manager.connection.stopVPNTunnel()
        result(error.map { Self.failure("stop_failed", $0) })
      }
    }
  }

  private func setOnDemand(_ on: Bool, _ result: @escaping FlutterResult) {
    load(creating: false) { manager, error in
      guard let manager else {
        result(error.map { Self.failure("save_failed", $0) })
        return
      }
      Self.connectOnDemand(manager, on)
      manager.saveToPreferences { error in
        result(error.map { Self.failure("save_failed", $0) })
      }
    }
  }

  private static func connectOnDemand(_ manager: NETunnelProviderManager, _ on: Bool) {
    let rule = NEOnDemandRuleConnect()
    rule.interfaceTypeMatch = .any
    manager.onDemandRules = [rule]
    manager.isOnDemandEnabled = on
  }

  /// Answers with what each of the system's calls took, for the start log.
  private func start(onDemand: Bool, _ result: @escaping FlutterResult) {
    var steps: [String] = []
    var since = Date()
    func lap(_ name: String) {
      steps.append("\(name)=\(Int(Date().timeIntervalSince(since) * 1000))ms")
      since = Date()
    }
    load(creating: true) { manager, error in
      lap("load")
      guard let manager else {
        result(Self.failure("save_failed", error))
        return
      }
      manager.isEnabled = true
      Self.connectOnDemand(manager, onDemand)
      manager.saveToPreferences { error in
        lap("save")
        if let error {
          result(Self.saveFailure(error))
          return
        }
        // A manager just saved starts only once it is read back.
        manager.loadFromPreferences { error in
          lap("reload")
          if let error {
            result(Self.failure("save_failed", error))
            return
          }
          self.manager = manager
          do {
            try manager.connection.startVPNTunnel()
            lap("start")
            result(steps.joined(separator: " "))
          } catch {
            result(Self.failure("start_failed", error))
          }
        }
      }
    }
  }

  private func load(
    creating: Bool, done: @escaping (NETunnelProviderManager?, Error?) -> Void
  ) {
    NETunnelProviderManager.loadAllFromPreferences { [weak self] managers, error in
      DispatchQueue.main.async {
        if let error {
          done(nil, error)
          return
        }
        let mine = managers?.first {
          ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier
            == Self.providerBundle
        }
        self?.manager = mine
        if mine != nil || !creating {
          done(mine, nil)
          return
        }
        let provider = NETunnelProviderProtocol()
        provider.providerBundleIdentifier = Self.providerBundle
        provider.serverAddress = "FlClashHX"
        let manager = NETunnelProviderManager()
        manager.protocolConfiguration = provider
        manager.localizedDescription = "FlClashHX"
        done(manager, nil)
      }
    }
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    sink = events
    let center = NotificationCenter.default
    observers = [
      center.addObserver(forName: .NEVPNStatusDidChange, object: nil, queue: .main) {
        [weak self] note in
        guard let connection = note.object as? NEVPNConnection else { return }
        self?.sink?(Self.name(of: connection.status))
      },
      center.addObserver(forName: .NEVPNConfigurationChange, object: nil, queue: .main) {
        [weak self] _ in self?.pushStatus()
      },
    ]
    pushStatus()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    observers.forEach(NotificationCenter.default.removeObserver)
    observers = []
    sink = nil
    return nil
  }

  private func pushStatus() {
    load(creating: false) { [weak self] manager, _ in
      self?.sink?(Self.name(of: manager?.connection.status ?? .disconnected))
    }
  }

  private static func name(of status: NEVPNStatus) -> String {
    switch status {
    case .connected: return "connected"
    case .connecting: return "connecting"
    case .reasserting: return "reasserting"
    case .disconnecting: return "disconnecting"
    case .invalid: return "invalid"
    default: return "disconnected"
    }
  }

  /// A declined "Add VPN Configurations" prompt fails the save this way; any other
  /// read or write failure shares the code, so it shows with the system's reason.
  private static func saveFailure(_ error: Error) -> FlutterError {
    let ns = error as NSError
    let declined =
      ns.domain == NEVPNErrorDomain
      && ns.code == NEVPNError.configurationReadWriteFailed.rawValue
      && ns.localizedDescription.lowercased().contains("permission denied")
    return failure(declined ? "permission_denied" : "save_failed", error)
  }

  private static func failure(_ code: String, _ error: Error?) -> FlutterError {
    FlutterError(code: code, message: error?.localizedDescription ?? code, details: nil)
  }
}
