import Foundation

/// The core's `log.watch` entries in core.log; before the tunnel is up, its warnings too in probe.log.
final class CoreLog {
    private static let cap: UInt64 = 4 << 20

    private let lock = NSLock()
    private let queue = DispatchQueue(label: "probe.corelog")
    private var handle: FileHandle?
    private var written: UInt64 = 0
    private var watching: (id: Int, sub: Int)?
    private var geo: String?
    private var starting = true

    var geoFile: String? { locked { geo } }

    func open() {
        queue.sync { reopen(keeping: false) }
    }

    /// Replaces the subscription with one from `level` up, whatever the profile's `log-level`.
    func watch(_ core: CoreSession, level: String) async {
        do {
            let opened = try await core.watch(
                "log.watch",
                ["level": level, "ignoreLogLevel": true]
            ) { [weak self] entries in self?.take(entries) }
            let old = locked { () -> (id: Int, sub: Int)? in
                defer { watching = opened }
                return watching
            }
            if let old { core.cancel(old) }
            ProbeLog.write("core log level=\(level)")
        } catch {
            ProbeLog.write("core log watch failed: \(error)")
        }
    }

    func tunnelUp() {
        locked {
            starting = false
            geo = nil
        }
    }

    private func take(_ entries: [[String: Any]]) {
        let starting = locked { self.starting }
        var lines = ""
        for entry in entries {
            let level = entry["level"] as? String ?? "?"
            let text = Self.redacted(entry["text"] as? String ?? "")
            let time = (entry["time"] as? NSNumber)?.int64Value ?? 0
            lines += "\(time) \(level) \(text)\n"
            if starting, let file = Self.downloading(text) {
                locked { geo = file }
                ProbeLog.write("core: \(text)")
            } else if starting, level == "warning" || level == "error" {
                ProbeLog.write("core \(level): \(text.prefix(300))")
            }
        }
        guard let data = lines.data(using: .utf8) else { return }
        queue.async { self.append(data) }
    }

    private static let secrets = [
        (try? NSRegularExpression(pattern: #"(?<=://)[^/\s@]+@"#), ""),
        (try? NSRegularExpression(pattern: #"(://[^/\s?#"']+)[/?#][^\s"']*"#), "$1/…"),
    ]

    /// Only a link's scheme and host are kept: a subscription's token can sit anywhere after.
    private static func redacted(_ text: String) -> String {
        var text = text
        for case let (regex?, template) in secrets {
            let range = NSRange(text.startIndex..., in: text)
            text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
        }
        return text
    }

    /// `Can't find <file>, start download` is what the core logs for a geo file a config waits on.
    private static func downloading(_ text: String) -> String? {
        guard text.hasPrefix("Can't find "), let end = text.range(of: ", start download") else {
            return nil
        }
        return String(text[text.index(text.startIndex, offsetBy: 11)..<end.lowerBound])
    }

    private func append(_ data: Data) {
        if written + UInt64(data.count) > Self.cap { reopen(keeping: true) }
        try? handle?.write(contentsOf: data)
        written += UInt64(data.count)
    }

    private func reopen(keeping: Bool) {
        try? handle?.close()
        let url = AppGroup.coreLogURL
        let previous = url.appendingPathExtension("1")
        try? FileManager.default.removeItem(at: previous)
        if keeping { try? FileManager.default.moveItem(at: url, to: previous) }
        FileManager.default.createFile(atPath: url.path, contents: nil)
        handle = try? FileHandle(forWritingTo: url)
        written = 0
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}
