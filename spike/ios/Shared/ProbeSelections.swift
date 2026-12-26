import Foundation

/// Picks per profile name, as store-selected keeps them, sent with each apply: the file stays as imported.
enum ProbeSelections {
    private struct Stored: Codable {
        var current = ""
        var profiles: [String: [String: String]] = [:]
    }

    static func use(profile: String) {
        update { $0.current = profile }
    }

    static func current() -> [String: String] {
        let stored = read()
        return stored.profiles[stored.current] ?? [:]
    }

    static func record(group: String, proxy: String) {
        update { stored in
            stored.profiles[stored.current, default: [:]][group] = proxy.isEmpty ? nil : proxy
        }
    }

    private static func read() -> Stored {
        guard let data = try? Data(contentsOf: AppGroup.selectionsURL),
              let stored = try? JSONDecoder().decode(Stored.self, from: data)
        else { return Stored() }
        return stored
    }

    private static func update(_ change: (inout Stored) -> Void) {
        var stored = read()
        change(&stored)
        guard let data = try? JSONEncoder().encode(stored) else { return }
        try? data.write(to: AppGroup.selectionsURL, options: .atomic)
    }
}
