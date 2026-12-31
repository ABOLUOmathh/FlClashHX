import Darwin
import Flutter
import Security
import UIKit
import UserNotifications

/// Starts the core the app links in, which the Dart side then opens sessions on through FFI.
final class IosHostPlugin: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "com.follow.clashhx/ios", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(IosHostPlugin(), channel: channel)
    ScriptNotificationOpener.shared.tapped = {
      channel.invokeMethod("scriptLinkTapped", arguments: nil)
    }
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "init":
      DispatchQueue.global(qos: .userInitiated).async {
        let error = Self.startCore()
        DispatchQueue.main.async { result(error) }
      }
    case "mitmTrusted":
      guard let arguments = call.arguments as? [String: Any],
        let leaf = arguments["leaf"] as? String,
        let ca = arguments["ca"] as? String,
        let host = arguments["host"] as? String
      else {
        result(FlutterError(code: "bad_arguments", message: "mitmTrusted needs leaf, ca and host", details: nil))
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        let trusted = Self.trusts(leaf: leaf, ca: ca, host: host)
        DispatchQueue.main.async { result(trusted) }
      }
    case "appGroupPath":
      result(SharedAccess.container?.path)
    case "appIdentity":
      let identity = AppIdentity.current
      var map: [String: Any] = [
        "appGroup": identity.appGroup, "derived": identity.derived,
        "tunnelBundle": TunnelPlugin.providerBundle,
      ]
      map["tunnelGroup"] = TunnelPlugin.tunnelGroup
      result(map)
    case "commit":
      result(Bundle.main.object(forInfoDictionaryKey: "FlClashHXCommit") as? String)
    case "tunnelAccess":
      DispatchQueue.global(qos: .userInitiated).async {
        let answer = Self.tunnelAccess()
        DispatchQueue.main.async { result(answer) }
      }
    case "takeScriptLink":
      result(ScriptNotificationOpener.shared.take())
    case "requestNotifications":
      UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
        DispatchQueue.main.async { result(granted) }
      }
    case "holdBackground":
      let seconds = (call.arguments as? [String: Any])?["seconds"] as? Int ?? 0
      holdBackground(seconds: seconds)
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private static func tunnelAccess() -> Any {
    guard SharedAccess.container != nil else {
      return FlutterError(code: "no_app_group", message: "the app group is not signed in", details: nil)
    }
    guard let socket = SharedAccess.socketPath else {
      return FlutterError(code: "socket_path_too_long", message: "the app group path is too long for a socket", details: nil)
    }
    do {
      return ["socket": socket, "token": try SharedAccess.token()]
    } catch {
      return FlutterError(code: "no_token", message: "\(error)", details: nil)
    }
  }

  private var backgroundTask = UIBackgroundTaskIdentifier.invalid
  private var backgroundHolds = 0

  /// The timer of an earlier hold must not end a later one.
  private func holdBackground(seconds: Int) {
    endBackgroundTask()
    backgroundHolds += 1
    let hold = backgroundHolds
    backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "FlClashHX certificate profile") {
      [weak self] in self?.endBackgroundTask()
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(max(seconds, 1))) { [weak self] in
      guard let self, self.backgroundHolds == hold else { return }
      self.endBackgroundTask()
    }
  }

  private func endBackgroundTask() {
    guard backgroundTask != .invalid else { return }
    UIApplication.shared.endBackgroundTask(backgroundTask)
    backgroundTask = .invalid
  }

  /// Judged as any app would judge a server: the TLS policy, with no anchor of our own.
  private static func trusts(leaf: String, ca: String, host: String) -> Bool {
    var chain = certificates(in: leaf)
    if chain.count == 1 {
      chain += certificates(in: ca)
    }
    guard !chain.isEmpty else { return false }
    var trust: SecTrust?
    let policy = SecPolicyCreateSSL(true, host as CFString)
    guard SecTrustCreateWithCertificates(chain as CFArray, policy, &trust) == errSecSuccess,
      let trust
    else { return false }
    return SecTrustEvaluateWithError(trust, nil)
  }

  private static func certificates(in pem: String) -> [SecCertificate] {
    pem.components(separatedBy: "-----BEGIN CERTIFICATE-----").dropFirst().compactMap { block in
      guard let body = block.components(separatedBy: "-----END CERTIFICATE-----").first,
        let der = Data(base64Encoded: body, options: .ignoreUnknownCharacters)
      else { return nil }
      return SecCertificateCreateWithData(nil, der as CFData)
    }
  }

  private static func startCore() -> String {
    let size = MemoryLayout<ConcordIosOptions>.size
    let appOffset = MemoryLayout<ConcordIosOptions>.offset(of: \.app)
    guard size == 32, appOffset == 28 else {
      return "ConcordIosOptions is \(size) bytes with app at \(appOffset ?? -1), the core expects 32 and 28"
    }
    if let missing = missingDartSymbol() {
      return "The app does not export \(missing), which Dart looks up"
    }
    var options = ConcordIosOptions(
      worker_threads: 0, memory_limit: 0, memory_safety_margin: 0, mitm: 1, app: 1)
    return concord_start(&options) == 0 ? "" : "The core did not start"
  }

  /// Taking these addresses also keeps the linker from dead-stripping functions only Dart calls.
  private static func missingDartSymbol() -> String? {
    let symbols: [(String, UnsafeRawPointer)] = [
      ("concord_init_dart_api",
       unsafeBitCast(concord_init_dart_api as @convention(c) (UnsafeRawPointer?) -> Int32,
                     to: UnsafeRawPointer.self)),
      ("concord_open",
       unsafeBitCast(concord_open as @convention(c) (Int64) -> UInt64, to: UnsafeRawPointer.self)),
      ("concord_send",
       unsafeBitCast(concord_send as @convention(c) (UInt64, UnsafePointer<UInt8>?, Int) -> Int32,
                     to: UnsafeRawPointer.self)),
      ("concord_close",
       unsafeBitCast(concord_close as @convention(c) (UInt64) -> Void, to: UnsafeRawPointer.self)),
    ]
    let process = UnsafeMutableRawPointer(bitPattern: -2)
    return symbols.first { name, address in
      dlsym(process, name).map(UnsafeRawPointer.init) != address
    }?.0
  }
}
