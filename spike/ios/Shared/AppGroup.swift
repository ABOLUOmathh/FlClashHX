import Foundation

enum AppGroup {
    static let id = "group.io.github.aboluomathh.flclashhx.probe"

    static var container: URL {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
            ?? FileManager.default.temporaryDirectory
    }

    static var configURL: URL { container.appendingPathComponent("config.yaml") }
    static var logURL: URL { container.appendingPathComponent("probe.log") }
    static var coreLogURL: URL { container.appendingPathComponent("core.log") }
    static var modulesURL: URL { container.appendingPathComponent("modules.json") }
    static var selectionsURL: URL { container.appendingPathComponent("selections.json") }
    /// What the running tunnel started with, see RunningSettings.
    static var runningURL: URL { container.appendingPathComponent("running.json") }
    /// A copy of the MITM CA's certificate the tunnel writes for the app to hand out.
    static var caURL: URL { container.appendingPathComponent("probe-ca.crt") }
}
