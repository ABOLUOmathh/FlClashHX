import Foundation

/// The lines of one module the core cannot read or does not take, from `mitm.readModule`,
/// without the lines that do take effect: the app only lists what goes wrong.
enum ModuleProblems {
    static func check(_ core: CoreSession, name: String?) async -> [String: Any] {
        guard let module = ProbeModules.load().first(where: { $0.name == name }) else {
            return ["error": "找不到模块 \(name ?? "")"]
        }
        do {
            let view = try await core.call("mitm.readModule", ["text": module.text])
            return ["result": summary(view as? [String: Any] ?? [:])]
        } catch {
            return ["error": String(describing: error)]
        }
    }

    static func summary(_ view: [String: Any]) -> [String: Any] {
        var issues: [[String: Any]] = []
        for (section, list) in view["issues"] as? [String: [[String: Any]]] ?? [:] {
            for issue in list {
                issues.append([
                    "line": issue["index"] as? Int ?? 0,
                    "section": section,
                    "message": issue["message"] as? String ?? "",
                ])
            }
        }
        issues.sort { ($0["line"] as? Int ?? 0) < ($1["line"] as? Int ?? 0) }
        let ignored = (view["ignored"] as? [[String: Any]] ?? []).map { line -> [String: Any] in
            [
                "line": line["line"] as? Int ?? 0,
                "text": String((line["text"] as? String ?? "").prefix(120)),
                "reason": line["reason"] as? String ?? "",
                "detail": line["detail"] as? String ?? "",
            ]
        }
        return ["issues": issues, "ignored": ignored]
    }
}
