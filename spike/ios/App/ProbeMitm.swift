import SwiftUI

/// A module as `mitm.moduleStatus` reports it, with the files it still lacks.
struct ProbeModuleState: Identifiable {
    struct Missing: Hashable {
        let file: String
        let reason: String
    }

    let name: String
    let inForce: Bool
    let total: Int
    let missing: [Missing]
    /// The lines the core cannot read or does not take, in Chinese, from `probe.moduleProblems`.
    var problems: [String] = []

    var id: String { name }

    init?(_ object: [String: Any]) {
        guard let name = object["name"] as? String else { return nil }
        self.name = name
        inForce = object["inForce"] as? Bool ?? false
        let resources = object["resources"] as? [[String: Any]] ?? []
        total = resources.count
        missing = resources.compactMap { resource in
            let state = resource["state"] as? String ?? ""
            guard state != "ok" else { return nil }
            let url = URL(string: resource["url"] as? String ?? "")
            let file = url.map { "\($0.host ?? "")/…/\($0.lastPathComponent)" } ?? "?"
            return Missing(file: file, reason: Self.reason(state, resource["error"] as? [String: Any]))
        }
    }

    private static func reason(_ state: String, _ error: [String: Any]?) -> String {
        if state == "fetching" { return "下载中" }
        guard let error else { return "还没下载" }
        let detail = error["detail"] as? String ?? ""
        switch error["reason"] as? String {
        case "timeout": return "超时：\(detail)"
        case "http": return "服务器返回 HTTP \(error["status"] as? Int ?? 0)"
        case "dns": return "域名解析失败：\(detail)"
        case "tls": return "TLS 失败：\(detail)"
        case "connection": return "连接失败：\(detail)"
        default: return detail.isEmpty ? "失败" : detail
        }
    }

    static func problems(_ answer: [String: Any]) -> [String] {
        let issues = (answer["issues"] as? [[String: Any]] ?? []).map { issue in
            "第 \(issue["line"] as? Int ?? 0) 行读不了：\(issue["message"] as? String ?? "")"
        }
        let ignored = (answer["ignored"] as? [[String: Any]] ?? []).map { line -> String in
            let reason = line["reason"] as? String ?? ""
            let detail = line["detail"] as? String ?? ""
            let why = (ignoreReasons[reason] ?? reason) + (detail.isEmpty ? "" : "，\(detail)")
            return "第 \(line["line"] as? Int ?? 0) 行不生效（\(why)）：\(line["text"] as? String ?? "")"
        }
        return issues + ignored
    }

    private static let ignoreReasons = [
        "section": "这个段不支持",
        "appOnly": "只对原 App 的功能有效",
        "proxies": "模块不能改节点和策略组",
        "setting": "这个设置项不从模块读取",
        "managedCa": "证书由 App 管理",
        "requirement": "条件不满足",
        "requirementUnreadable": "条件读不懂",
        "scriptType": "不支持这种脚本类型",
        "event": "不支持这个事件",
        "disabled": "行内已关闭",
        "finalRule": "FINAL 规则不从模块读取",
        "deviceRule": "只有苹果系统知道的条件",
        "ruleType": "不支持这种规则",
        "policy": "策略为空",
        "nestedRuleSet": "规则集里不能再套规则集",
        "reflect": "不支持 reflect",
        "skipVerifyAll": "不能对所有主机关闭证书校验",
        "noAttachment": "找不到它引用的附件",
        "unreadable": "格式读不懂",
        "condition": "这种条件判断不了",
        "runtimeValue": "用到只有请求时才知道的值",
    ]
}

extension ProbeModel {
    func loadModuleStates() async {
        do {
            let answer = try await callTunnel("mitm.moduleStatus", [:]) as? [String: Any] ?? [:]
            var states = (answer["modules"] as? [[String: Any]] ?? []).compactMap(ProbeModuleState.init)
            for index in states.indices {
                let reply = try? await callTunnel("probe.moduleProblems", ["name": states[index].name])
                states[index].problems = ProbeModuleState.problems(reply as? [String: Any] ?? [:])
            }
            moduleStates = states
            moduleError = nil
        } catch {
            moduleError = "读取模块状态失败：\(error.localizedDescription)"
        }
    }

    func refetch(_ name: String) async {
        do {
            _ = try await callTunnel("mitm.fetchModule", ["name": name])
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            await loadModuleStates()
        } catch {
            moduleError = "重新下载失败：\(error.localizedDescription)"
        }
    }

    func checkTrust() async {
        caTrust = "检查中…"
        do {
            let answer = try await callTunnel("probe.caTrust", [:]) as? [String: Any] ?? [:]
            if answer["trusted"] as? Bool == true {
                caTrust = "已信任"
            } else {
                caTrust = "未信任：请按下面的步骤安装并开启完全信任"
            }
        } catch {
            caTrust = "检查失败：\(error.localizedDescription)"
        }
    }

    /// Stops the tunnel, waits until the system has it down, then starts it with the settings
    /// as they are now.
    func restart() async {
        restarting = true
        defer { restarting = false }
        stop()
        var waited = 0
        while manager?.connection.status != .disconnected, waited < 60 {
            try? await Task.sleep(nanoseconds: 250_000_000)
            waited += 1
        }
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        await start()
    }

    static let caSteps = """
        1. 点“导出 MITM 证书”，在分享面板里选“存储到文件”。
        2. 打开“文件”App，点刚存的 FlClashHX-Probe-CA.crt，提示“已下载描述文件”。
        3. 打开“设置”，点顶部的“已下载描述文件”（或“通用 → VPN 与设备管理”），安装它。
        4. 打开“设置 → 通用 → 关于本机 → 证书信任设置”，打开它的完全信任开关。
        5. 回到这里点“检查证书是否已信任”。
        """
}

struct RestartBanner: View {
    @ObservedObject var model: ProbeModel

    var body: some View {
        Section {
            Text(model.running == nil
                ? "无法确认正在运行的 VPN 用的是什么设置：它可能是旧版启动的，或者是从系统“设置 → VPN”、按需连接拉起的。重启一次，让它用现在的设置。"
                : "MITM 开关、模拟证书版或模块改过了，正在运行的 VPN 还在用启动时的设置。")
                .font(.footnote)
            Button(model.restarting ? "正在重启…" : "重启 VPN 让改动生效") {
                Task { await model.restart() }
            }
            .disabled(model.restarting)
        }
    }
}

struct MitmStatusSection: View {
    @ObservedObject var model: ProbeModel

    var body: some View {
        Section {
            LabeledContent("证书", value: model.caTrust ?? "未检查")
            Button("检查证书是否已信任") { Task { await model.checkTrust() } }
            if let error = model.moduleError {
                Text(error).font(.footnote).foregroundStyle(.red)
            }
            ForEach(model.moduleStates) { module in
                VStack(alignment: .leading, spacing: 4) {
                    LabeledContent(
                        module.name,
                        value: "\(module.total - module.missing.count)/\(module.total) 个文件"
                            + (module.inForce ? "" : "，未生效")
                    )
                    ForEach(module.missing, id: \.self) { missing in
                        Text("\(missing.file)：\(missing.reason)")
                            .font(.caption).foregroundStyle(.red)
                    }
                    ForEach(module.problems.prefix(8), id: \.self) { problem in
                        Text(problem).font(.caption).foregroundStyle(.orange)
                    }
                    if module.problems.count > 8 {
                        Text("还有 \(module.problems.count - 8) 行没列出").font(.caption).foregroundStyle(.secondary)
                    }
                    if !module.missing.isEmpty {
                        Button("重新下载") { Task { await model.refetch(module.name) } }
                            .font(.footnote)
                    }
                }
            }
            Button("刷新模块状态") { Task { await model.loadModuleStates() } }
        } header: {
            Text("MITM 状态")
        } footer: {
            Text("模块引用的脚本先按规则下载，连不上时内核会改走直连再试；"
                + "启动后 20 秒、1 分钟、3 分钟还会自动补下没下到的文件。")
        }
        .task(id: model.connected) {
            guard model.connected else { return }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            await model.loadModuleStates()
            await model.checkTrust()
        }
    }
}
