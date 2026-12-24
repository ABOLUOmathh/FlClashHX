import NetworkExtension
import SwiftUI

@main
struct ProbeApp: App {
    var body: some Scene {
        WindowGroup { ProbeView() }
    }
}

@MainActor
final class ProbeModel: ObservableObject {
    @Published var status = "未安装"
    @Published var log = ""
    @Published var mitm = false
    @Published var hasConfig = false

    private var manager: NETunnelProviderManager?
    private var timer: Timer?

    private static let tunnelBundle = "io.github.aboluomathh.flclashhx.probe.tunnel"

    private var documentsConfig: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("config.yaml")
    }

    func appear() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        Task { await load() }
    }

    func refresh() {
        hasConfig = FileManager.default.fileExists(atPath: documentsConfig.path)
        if let text = try? String(contentsOf: AppGroup.logURL, encoding: .utf8) {
            log = text.split(separator: "\n", omittingEmptySubsequences: false)
                .suffix(40).joined(separator: "\n")
        }
        if let connection = manager?.connection {
            status = Self.describe(connection.status)
        }
    }

    func load() async {
        let managers = (try? await NETunnelProviderManager.loadAllFromPreferences()) ?? []
        manager = managers.first
        status = manager == nil ? "未安装" : Self.describe(manager!.connection.status)
    }

    func install() async {
        let manager = self.manager ?? NETunnelProviderManager()
        let proto = NETunnelProviderProtocol()
        proto.providerBundleIdentifier = Self.tunnelBundle
        proto.serverAddress = "FlClashHX Probe"
        manager.protocolConfiguration = proto
        manager.localizedDescription = "FlClashHX Probe"
        manager.isEnabled = true
        do {
            try await manager.saveToPreferences()
            try await manager.loadFromPreferences()
            self.manager = manager
            status = Self.describe(manager.connection.status)
        } catch {
            status = "安装失败：\(error.localizedDescription)"
        }
    }

    func start() {
        guard let manager else { status = "请先安装 VPN 配置"; return }
        guard hasConfig else { status = "Documents 里没有 config.yaml"; return }
        do {
            let target = AppGroup.configURL
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.copyItem(at: documentsConfig, to: target)
            try manager.connection.startVPNTunnel(options: ["mitm": NSNumber(value: mitm)])
        } catch {
            status = "启动失败：\(error.localizedDescription)"
        }
    }

    func stop() {
        manager?.connection.stopVPNTunnel()
    }

    private static func describe(_ status: NEVPNStatus) -> String {
        switch status {
        case .invalid: return "无效"
        case .disconnected: return "已断开"
        case .connecting: return "连接中"
        case .connected: return "已连接"
        case .reasserting: return "重连中"
        case .disconnecting: return "断开中"
        @unknown default: return "未知"
        }
    }
}

struct ProbeView: View {
    @StateObject private var model = ProbeModel()

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("状态：\(model.status)")
                if !model.hasConfig {
                    Text("用“文件”App 把 config.yaml 放进“我的 iPhone → FlClashHX Probe”")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
                Toggle("开启 MITM", isOn: $model.mitm)
                HStack {
                    Button("安装 VPN 配置") { Task { await model.install() } }
                    Button("启动") { model.start() }
                        .disabled(!model.hasConfig)
                    Button("停止") { model.stop() }
                }
                .buttonStyle(.bordered)
                ScrollView {
                    Text(model.log)
                        .font(.system(.caption2, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
            }
            .padding()
            .navigationTitle("FlClashHX Probe")
        }
        .onAppear { model.appear() }
    }
}
