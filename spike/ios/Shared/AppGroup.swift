import Foundation

enum AppGroup {
    static let id = "group.io.github.aboluomathh.flclashhx.probe"

    static var container: URL {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
            ?? FileManager.default.temporaryDirectory
    }

    static var configURL: URL { container.appendingPathComponent("config.yaml") }
    static var logURL: URL { container.appendingPathComponent("probe.log") }
}
