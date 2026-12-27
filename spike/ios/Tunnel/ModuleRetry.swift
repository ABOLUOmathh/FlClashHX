import Foundation

/// Logs how the core's fetch of the modules' files went, and asks again for those missing.
enum ModuleRetry {
    private static let waits: [UInt64] = [20, 60, 180]

    static func watch(_ core: CoreSession) async {
        for (round, wait) in waits.enumerated() {
            try? await Task.sleep(nanoseconds: wait * 1_000_000_000)
            guard let answer = try? await core.call("mitm.moduleStatus", [:]),
                  let modules = (answer as? [String: Any])?["modules"] as? [[String: Any]]
            else { return }
            var short: [String] = []
            for module in modules {
                let name = module["name"] as? String ?? "?"
                let resources = module["resources"] as? [[String: Any]] ?? []
                let failed = resources.filter { ["failed", "missing"].contains($0["state"] as? String) }
                ProbeLog.write("module \(name) files \(resources.count - failed.count)/\(resources.count)"
                    + failed.map { " missing \(host($0["url"])): \(reason($0))" }.joined())
                if !failed.isEmpty { short.append(name) }
            }
            guard !short.isEmpty, round < waits.count - 1 else { return }
            for name in short { _ = try? await core.call("mitm.fetchModule", ["name": name]) }
        }
    }

    static func host(_ url: Any?) -> String {
        guard let text = url as? String, let parsed = URL(string: text), let host = parsed.host
        else { return "<link>" }
        return "\(host)/…\(parsed.lastPathComponent)"
    }

    static func reason(_ resource: [String: Any]) -> String {
        guard let error = resource["error"] as? [String: Any] else { return "not fetched yet" }
        return "\(error["reason"] as? String ?? "?") \(error["detail"] as? String ?? "")"
    }
}
