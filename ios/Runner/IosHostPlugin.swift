import Darwin
import Flutter
import UIKit

/// Starts the core the app links in, which the Dart side then opens sessions on through FFI.
final class IosHostPlugin: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "com.follow.clashhx/ios", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(IosHostPlugin(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "init":
      DispatchQueue.global(qos: .userInitiated).async {
        let error = Self.startCore()
        DispatchQueue.main.async { result(error) }
      }
    default:
      result(FlutterMethodNotImplemented)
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
