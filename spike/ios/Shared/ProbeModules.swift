import Foundation

/// A Surge, Loon or Quantumult X module the user imported, kept whole for the core to read.
struct ProbeModule: Codable, Identifiable, Equatable {
    var name: String
    var url: String
    var text: String
    var id: String { name }
}

enum ProbeModules {
    static func load() -> [ProbeModule] {
        guard let data = try? Data(contentsOf: AppGroup.modulesURL) else { return [] }
        return (try? JSONDecoder().decode([ProbeModule].self, from: data)) ?? []
    }

    static func save(_ modules: [ProbeModule]) throws {
        let data = try JSONEncoder().encode(modules)
        try data.write(to: AppGroup.modulesURL, options: .atomic)
    }
}
