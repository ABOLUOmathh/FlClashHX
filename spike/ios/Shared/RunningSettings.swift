import CryptoKit
import Foundation

/// Written by the tunnel, so a run the app did not start (Settings, on demand) still says what it uses.
struct RunningSettings: Codable, Equatable {
    var mitm: Bool
    /// The limit left as the system set it, as a certificate build gets it.
    var strict: Bool
    /// The modules' digest; with MITM off the modules take no effect, so it is empty.
    var modules: String
    var started: Date

    init(mitm: Bool, strict: Bool, modules: [ProbeModule], started: Date = Date()) {
        self.mitm = mitm
        self.strict = strict
        self.modules = Self.digest(mitm: mitm, modules: modules)
        self.started = started
    }

    func matches(mitm: Bool, strict: Bool, modules: [ProbeModule]) -> Bool {
        self.mitm == mitm && self.strict == strict
            && self.modules == Self.digest(mitm: mitm, modules: modules)
    }

    private static func digest(mitm: Bool, modules: [ProbeModule]) -> String {
        guard mitm else { return "" }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = (try? encoder.encode(modules)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func read() -> RunningSettings? {
        guard let data = try? Data(contentsOf: AppGroup.runningURL) else { return nil }
        return try? JSONDecoder().decode(RunningSettings.self, from: data)
    }

    func write() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: AppGroup.runningURL, options: .atomic)
    }

    static func clear() {
        try? FileManager.default.removeItem(at: AppGroup.runningURL)
    }
}
