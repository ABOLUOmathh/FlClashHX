import Foundation

/// The tunnel's own steps, for the device checklist; never the token or a config.
enum TunnelLog {
  private static let limit = 1 << 20
  private static let queue = DispatchQueue(label: "flclashhx.tunnel.log")
  private static let stamp: ISO8601DateFormatter = {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter
  }()

  static var file: URL? {
    SharedAccess.container?.appendingPathComponent("home/logs/tunnel.log")
  }

  static func write(_ message: String) {
    let line = "\(stamp.string(from: Date())) \(message)\n"
    queue.async {
      guard let file else { return }
      let manager = FileManager.default
      try? manager.createDirectory(
        at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      let size = (try? manager.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0
      if size > limit {
        let old = file.appendingPathExtension("1")
        try? manager.removeItem(at: old)
        try? manager.moveItem(at: file, to: old)
      }
      guard let data = line.data(using: .utf8) else { return }
      if let handle = try? FileHandle(forWritingTo: file) {
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: data)
      } else {
        try? data.write(to: file)
      }
    }
  }
}
