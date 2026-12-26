import NetworkExtension
import SwiftUI

struct ProbeGroup: Identifiable {
    let name: String
    let kind: String
    let now: String?
    let fixed: String?
    let members: [String]
    let testURL: String

    var id: String { name }

    init?(_ object: [String: Any]) {
        guard let name = object["name"] as? String, object["hidden"] as? Bool != true else {
            return nil
        }
        self.name = name
        kind = object["type"] as? String ?? ""
        now = object["now"] as? String
        fixed = (object["fixed"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        members = object["all"] as? [String] ?? []
        testURL = object["testUrl"] as? String ?? ""
    }

    var kindName: String {
        switch kind {
        case "Selector": return "手动选择"
        case "URLTest": return "自动选择"
        case "Fallback": return "故障转移"
        case "LoadBalance": return "负载均衡"
        case "Relay": return "链式代理"
        case "Smart": return "智能选择"
        default: return kind
        }
    }
}

struct TunnelCallError: LocalizedError {
    let errorDescription: String?
}

extension ProbeModel {
    private static let testsAtOnce = 6
    private static let testTimeoutMs = 5000

    func callTunnel(_ method: String, _ params: [String: Any]) async throws -> Any {
        guard connected, let session = manager?.connection as? NETunnelProviderSession else {
            throw TunnelCallError(errorDescription: "VPN 没有连接")
        }
        let message = try JSONSerialization.data(withJSONObject: ["method": method, "params": params])
        let reply: Data? = try await withCheckedThrowingContinuation { continuation in
            do {
                try session.sendProviderMessage(message) { continuation.resume(returning: $0) }
            } catch {
                continuation.resume(throwing: error)
            }
        }
        guard let reply,
              let object = try? JSONSerialization.jsonObject(with: reply) as? [String: Any]
        else { throw TunnelCallError(errorDescription: "隧道没有回应") }
        if let error = object["error"] as? String {
            throw TunnelCallError(errorDescription: error)
        }
        return object["result"] ?? NSNull()
    }

    func loadGroups() async {
        do {
            let answer = try await callTunnel("proxy.groups", [:]) as? [String: Any] ?? [:]
            let listed = (answer["groups"] as? [[String: Any]] ?? []).compactMap(ProbeGroup.init)
            let byName = Dictionary(listed.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
            let order = answer["order"] as? [String] ?? listed.map(\.name)
            groups = order.compactMap { byName[$0] }.filter { $0.name != "GLOBAL" }
            groupsError = nil
        } catch {
            groupsError = "读取策略组失败：\(error.localizedDescription)"
        }
    }

    /// An empty `proxy` clears the pick, which puts an automatic group back on its own choice.
    func select(_ proxy: String, in group: ProbeGroup) async {
        do {
            _ = try await callTunnel("proxy.select", ["group": group.name, "proxy": proxy])
            await loadGroups()
        } catch {
            groupsError = "切换失败：\(error.localizedDescription)"
        }
    }

    func testDelays(of group: ProbeGroup) async {
        let url = group.testURL
        testing.formUnion(group.members)
        await withTaskGroup(of: (String, Int).self) { tasks in
            var queue = group.members.makeIterator()
            for _ in 0..<Self.testsAtOnce {
                guard let name = queue.next() else { break }
                tasks.addTask { (name, await self.delay(of: name, url: url)) }
            }
            while let tested = await tasks.next() {
                let (name, value) = tested
                delays[name] = value
                testing.remove(name)
                if let name = queue.next() {
                    tasks.addTask { (name, await self.delay(of: name, url: url)) }
                }
            }
        }
    }

    private func delay(of name: String, url: String) async -> Int {
        var params: [String: Any] = ["proxy": name, "timeout": Self.testTimeoutMs]
        if !url.isEmpty { params["url"] = url }
        let answer = try? await callTunnel("delay.test", params) as? [String: Any]
        return answer?["value"] as? Int ?? -2
    }

    func delayText(_ name: String) -> String {
        if testing.contains(name) { return "测试中" }
        switch delays[name] {
        case nil: return ""
        case .some(let value) where value > 0: return "\(value) ms"
        case .some(-1): return "超时"
        default: return "失败"
        }
    }
}

struct GroupsSection: View {
    @ObservedObject var model: ProbeModel

    var body: some View {
        Section {
            if let error = model.groupsError {
                Text(error).font(.footnote).foregroundStyle(.red)
            }
            ForEach(model.groups) { group in
                NavigationLink {
                    GroupView(model: model, name: group.name)
                } label: {
                    LabeledContent(group.name, value: group.now ?? group.kindName)
                }
            }
            Button("刷新策略组") { Task { await model.loadGroups() } }
        } header: {
            Text("策略组")
        } footer: {
            Text("点进组里切换节点，立即生效，并像 FlClash 一样断开已有连接；"
                + "选择按配置记住，下次启动沿用。导入的配置文件不会被修改。")
        }
        .task(id: model.connected) {
            if model.connected { await model.loadGroups() }
        }
    }
}

struct GroupView: View {
    @ObservedObject var model: ProbeModel
    let name: String

    private var group: ProbeGroup? { model.groups.first { $0.name == name } }

    var body: some View {
        List {
            if let error = model.groupsError {
                Text(error).font(.footnote).foregroundStyle(.red)
            }
            if let group {
                summary(group)
                Section {
                    ForEach(group.members, id: \.self) { member in
                        row(member, in: group)
                    }
                }
            } else {
                Text("当前配置里没有这个组")
            }
        }
        .navigationTitle(name)
        .toolbar {
            Button("测延迟") {
                if let group { Task { await model.testDelays(of: group) } }
            }
            .disabled(group == nil || !model.testing.isEmpty)
        }
        .task { await model.loadGroups() }
    }

    @ViewBuilder
    private func summary(_ group: ProbeGroup) -> some View {
        Section {
            LabeledContent("类型", value: group.kindName)
            LabeledContent(group.kind == "Selector" ? "当前节点" : "当前选中", value: group.now ?? "—")
            if group.kind != "Selector", let fixed = group.fixed {
                LabeledContent("已固定", value: fixed)
                Button("恢复自动选择") { Task { await model.select("", in: group) } }
            }
        } footer: {
            if group.kind != "Selector" {
                Text("\(group.kindName)由内核按延迟挑选；点选某个节点会把它固定下来。")
            }
        }
    }

    private func row(_ member: String, in group: ProbeGroup) -> some View {
        Button {
            Task { await model.select(member, in: group) }
        } label: {
            HStack {
                Image(systemName: "checkmark")
                    .opacity(member == group.now ? 1 : 0)
                Text(member).foregroundStyle(.primary)
                Spacer()
                Text(model.delayText(member))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }
}
