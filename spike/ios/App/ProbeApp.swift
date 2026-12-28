import NetworkExtension
import SwiftUI
import UIKit
import UniformTypeIdentifiers

@main
struct ProbeApp: App {
    @StateObject private var model = ProbeModel()

    var body: some Scene {
        WindowGroup {
            ProbeView(model: model)
                .onOpenURL { url in Task { await model.open(url) } }
        }
    }
}

/// What a file the user picks is for.
enum ImportTarget {
    case profile
    case module
}

/// A link from outside asking to install something; it waits for the user to confirm.
enum PendingInstall {
    case config(URL)
    case module(URL)

    var url: URL {
        switch self {
        case .config(let url), .module(let url): return url
        }
    }

    var title: String {
        switch self {
        case .config: return "导入这个配置？"
        case .module: return "添加这个模块？"
        }
    }
}

struct ShareItem: Identifiable {
    let url: URL
    var id: String { url.path }
}

@MainActor
final class ProbeModel: ObservableObject {
    @Published var status = "未安装"
    @Published var connected = false
    @Published var log = ""
    @Published var mitm: Bool {
        didSet { defaults.set(mitm, forKey: "mitm") }
    }
    @Published var strict: Bool {
        didSet { defaults.set(strict, forKey: "strict") }
    }
    @Published var configName: String?
    @Published var subscriptionURL: String
    @Published var moduleURL = ""
    @Published var modules: [ProbeModule] = []
    @Published var message: String?
    @Published var busy = false
    @Published var hasCA = false
    @Published var limitLine: String?
    @Published var budgetLine: String?
    @Published var peak: Double?
    @Published var failure: String?
    @Published var pending: PendingInstall?
    @Published var groups: [ProbeGroup] = []
    @Published var groupsError: String?
    @Published var delays: [String: Int] = [:]
    @Published var testing: Set<String> = []
    @Published var moduleStates: [ProbeModuleState] = []
    @Published var moduleError: String?
    @Published var caTrust: String?
    @Published var restarting = false
    @Published private(set) var vpnStatus = NEVPNStatus.invalid
    /// What the running tunnel wrote it started with; nil when this run wrote nothing.
    @Published private(set) var running: RunningSettings?

    private(set) var manager: NETunnelProviderManager?
    private var startFailure: String?
    private var stage: String?
    private var runStarted: Date?
    private var timer: Timer?
    private let defaults = UserDefaults.standard

    private static let tunnelBundle = "io.github.aboluomathh.flclashhx.probe.tunnel"

    init() {
        subscriptionURL = UserDefaults.standard.string(forKey: "subscription") ?? ""
        configName = UserDefaults.standard.string(forKey: "configName")
        mitm = UserDefaults.standard.bool(forKey: "mitm")
        strict = UserDefaults.standard.bool(forKey: "strict")
        modules = ProbeModules.load()
    }

    /// When the user last asked for a start, kept across launches of the app.
    private var startRequested: Date? {
        get {
            let stamp = defaults.double(forKey: "startRequested")
            return stamp > 0 ? Date(timeIntervalSince1970: stamp) : nil
        }
        set { defaults.set(newValue?.timeIntervalSince1970 ?? 0, forKey: "startRequested") }
    }

    var runningMitm: Bool { running?.mitm == true }

    /// Also when the run wrote no record: then what it uses cannot be told.
    var needsRestart: Bool {
        vpnStatus == .connected && !restarting
            && running?.matches(mitm: mitm, strict: strict, modules: modules) != true
    }

    private var documentsConfig: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("config.yaml")
    }

    var hasConfig: Bool { FileManager.default.fileExists(atPath: AppGroup.configURL.path) }

    func appear() {
        adoptDocumentsConfig()
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        Task { await load() }
    }

    /// A config.yaml dropped in through the Files app is taken in once and then removed.
    private func adoptDocumentsConfig() {
        guard let data = try? Data(contentsOf: documentsConfig) else { return }
        if importProfile(data, name: "config.yaml（文件 App）") {
            try? FileManager.default.removeItem(at: documentsConfig)
        }
    }

    func refresh() {
        hasCA = FileManager.default.fileExists(atPath: AppGroup.caURL.path)
        if let text = try? String(contentsOf: AppGroup.logURL, encoding: .utf8) {
            let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
            log = lines.suffix(40).joined(separator: "\n")
            summarize(lines)
        } else {
            log = ""
            summarize([])
        }
        running = currentRecord()
        if let connection = manager?.connection {
            vpnStatus = connection.status
            status = Self.describe(connection.status)
            connected = connection.status != .disconnected && connection.status != .invalid
            if connection.status == .disconnected, runIsCurrent, let startFailure {
                status = "启动失败：\(startFailure)"
            } else if connection.status == .connecting {
                status = connectingText()
            }
        }
    }

    /// Whether the last run in the log began after the last start the user asked for: the
    /// system may take a while to launch the tunnel, and until then the log is the old run's.
    private var runIsCurrent: Bool {
        guard let runStarted, let startRequested else { return startRequested == nil }
        return runStarted >= startRequested.addingTimeInterval(-2)
    }

    /// A record older than the last run in the log is a run's that ended without stopping.
    private func currentRecord() -> RunningSettings? {
        guard let record = RunningSettings.read() else { return nil }
        if let runStarted, record.started < runStarted.addingTimeInterval(-2) { return nil }
        return record
    }

    private func connectingText() -> String {
        let waited = Int(Date().timeIntervalSince(startRequested ?? Date()))
        var doing = "等待系统拉起隧道"
        if runIsCurrent {
            doing = "正在加载配置"
            if let stage, stage.hasPrefix("geo ") {
                doing = "正在下载 GeoIP（\(stage.split(separator: " ").dropFirst(2).joined(separator: " "))）"
            }
        }
        var text = "连接中：\(doing)（已等 \(waited) 秒）"
        if waited >= 30 {
            text += "\n等太久了：点“停止”，等状态变成“已断开”后再启动。"
        }
        return text
    }

    private static let logTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        return formatter
    }()

    /// The numbers the probe is for, from the last run in the log.
    private func summarize(_ lines: [Substring]) {
        let start = lines.lastIndex { $0.contains("---- tunnel start") } ?? lines.startIndex
        let run = lines[start...]
        runStarted = run.first.flatMap { (line: Substring) -> Date? in
            guard let range = line.range(of: "---- tunnel start ") else { return nil }
            return Self.logTime.date(from: String(line[range.upperBound...].prefix(25)))
        }
        limitLine = run.last { $0.contains("] limit ") }.map { Self.after("limit ", in: $0) }
        budgetLine = run.last { $0.contains("] budget ") }.map { Self.after("budget ", in: $0) }
        failure = run.last { $0.contains("failed") }.map { Self.after("] ", in: $0) }
        startFailure = run.last { $0.contains("] start failed: ") }.map { Self.after("start failed: ", in: $0) }
        stage = run.last { $0.contains("] stage ") }.map { Self.after("] stage ", in: $0) }
        peak = run.compactMap { line -> Double? in
            guard let range = line.range(of: "peak=") else { return nil }
            return Double(line[range.upperBound...].prefix { $0.isNumber || $0 == "." })
        }.max()
    }

    private static func after(_ marker: String, in line: Substring) -> String {
        guard let range = line.range(of: marker) else { return String(line) }
        return String(line[range.upperBound...])
    }

    var summaryText: String {
        [
            "limit \(limitLine ?? "-")",
            "budget \(budgetLine ?? "-")",
            "peak \(peak.map { String(format: "%.1f MiB", $0) } ?? "-")",
            "mitm \(mitm) strict \(strict) modules \(modules.count)",
            failure.map { "last failure: \($0)" } ?? "",
        ].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    // MARK: VPN

    func load() async {
        let managers = (try? await NETunnelProviderManager.loadAllFromPreferences()) ?? []
        manager = managers.first
        refresh()
        if manager == nil { status = "未安装" }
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
            refresh()
        } catch {
            status = "安装失败：\(error.localizedDescription)"
        }
    }

    func start() async {
        if manager == nil { await install() }
        guard let manager else { return }
        guard hasConfig else { message = "请先导入配置"; return }
        guard manager.connection.status != .disconnecting else {
            message = "上一次的 VPN 还在断开，等状态变成“已断开”后再启动"
            return
        }
        startRequested = Date()
        caTrust = nil
        moduleStates = []
        do {
            try manager.connection.startVPNTunnel(options: [
                "mitm": NSNumber(value: mitm),
                "strict": NSNumber(value: strict),
            ])
        } catch {
            status = "启动失败：\(error.localizedDescription)"
        }
    }

    func stop() {
        manager?.connection.stopVPNTunnel()
    }

    // MARK: Profiles

    static func looksLikeProfile(_ text: String) -> Bool {
        text.range(of: #"(?m)^(proxies|proxy-providers)\s*:"#, options: .regularExpression) != nil
    }

    @discardableResult
    func importProfile(_ data: Data, name: String) -> Bool {
        guard let text = String(data: data, encoding: .utf8), Self.looksLikeProfile(text) else {
            message = "“\(name)”不是 Clash 配置（找不到 proxies 或 proxy-providers）。"
                + "如果是节点链接或 Base64 订阅，请先用 Sub-Store 或订阅转换转成 Clash 格式。"
            return false
        }
        do {
            try data.write(to: AppGroup.configURL, options: .atomic)
            configName = name
            defaults.set(name, forKey: "configName")
            ProbeSelections.use(profile: name)
            let size = ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)
            message = "已导入配置：\(name)（\(size)）" + (connected ? "，重新启动 VPN 后生效" : "")
            return true
        } catch {
            message = "保存配置失败：\(error.localizedDescription)"
            return false
        }
    }

    func downloadSubscription() async {
        let raw = subscriptionURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = Self.webURL(raw) else { message = "订阅链接无效"; return }
        guard let fetched = await fetch(url, agent: "clash.meta") else { return }
        let (data, response) = fetched
        defaults.set(raw, forKey: "subscription")
        importProfile(data, name: Self.filename(response) ?? url.host ?? "订阅")
    }

    func pasteFromClipboard() async {
        guard let text = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty
        else { message = "剪贴板是空的"; return }
        if Self.webURL(text) != nil {
            subscriptionURL = text
            await downloadSubscription()
        } else {
            importProfile(Data(text.utf8), name: "剪贴板")
        }
    }

    // MARK: Modules

    static func moduleName(_ text: String) -> String? {
        guard let range = text.range(of: #"(?m)^#!name\s*=\s*.+$"#, options: .regularExpression),
              let equals = text[range].firstIndex(of: "=")
        else { return nil }
        let name = text[text.index(after: equals)..<range.upperBound]
            .trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    func addModule(_ data: Data, source: String, fallbackName: String) {
        guard let text = String(data: data, encoding: .utf8),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { message = "模块内容为空或不是文本"; return }
        guard !Self.looksLikeWebPage(data) else { message = "不是模块文件：内容是网页（HTML）"; return }
        let name = Self.moduleName(text) ?? fallbackName
        let replaced = modules.contains { $0.name == name }
        var list = modules.filter { $0.name != name }
        list.append(ProbeModule(name: name, url: source, text: text))
        do {
            try ProbeModules.save(list)
            modules = list
            message = (replaced ? "已替换同名模块：" : "已添加模块：") + name
                + (mitm ? "" : "（打开“开启 MITM”后才会生效）")
                + (connected ? "，重启 VPN 后生效" : "")
        } catch {
            message = "保存模块失败：\(error.localizedDescription)"
        }
    }

    /// Some sites hand a module only to the app they name: the others get a web page.
    private static let moduleAgents = ["Surge iOS/3000", "Quantumult%20X/1.5.0", "Loon/3.2.1"]

    static func looksLikeWebPage(_ data: Data) -> Bool {
        let head = String(decoding: data.prefix(1024), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return head.hasPrefix("<!doctype html") || head.hasPrefix("<html") || head.contains("<head>")
    }

    func downloadModule() async {
        let raw = moduleURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = Self.webURL(raw) else { message = "模块链接无效"; return }
        for agent in Self.moduleAgents {
            guard let fetched = await fetch(url, agent: agent) else { return }
            if Self.looksLikeWebPage(fetched.0) { continue }
            addModule(fetched.0, source: raw, fallbackName: url.deletingPathExtension().lastPathComponent)
            moduleURL = ""
            return
        }
        message = "不是模块文件：用 Surge、圈X、Loon 的身份下载，服务器返回的都是网页。"
            + "请换成模块的原始链接（.sgmodule、.plugin、.conf 等）。"
    }

    func removeModules(at offsets: IndexSet) {
        var list = modules
        list.remove(atOffsets: offsets)
        try? ProbeModules.save(list)
        modules = list
    }

    // MARK: Files and links

    /// With no target, a file that reads as a Clash profile is one, anything else a module.
    func importFile(_ url: URL, as target: ImportTarget?) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            message = "读取文件失败：\(url.lastPathComponent)"
            return
        }
        let text = String(data: data, encoding: .utf8) ?? ""
        switch target ?? (Self.looksLikeProfile(text) ? .profile : .module) {
        case .profile: importProfile(data, name: url.lastPathComponent)
        case .module:
            addModule(data, source: url.lastPathComponent,
                      fallbackName: url.deletingPathExtension().lastPathComponent)
        }
    }

    /// A file opened in the app, or `flclashhx-probe://install-config?url=…` and
    /// `flclashhx-probe://install-module?url=…`.
    func open(_ url: URL) async {
        if url.isFileURL {
            importFile(url, as: nil)
            return
        }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        guard let link = query?.first(where: { $0.name == "url" })?.value,
              let target = Self.webURL(link)
        else { message = "链接无效：\(url.absoluteString)"; return }
        // Any web page can open this scheme, so nothing is fetched until the user says so.
        switch url.host {
        case "install-config": pending = .config(target)
        case "install-module": pending = .module(target)
        default: message = "不认识的链接：\(url.absoluteString)"
        }
    }

    func confirm(_ install: PendingInstall) async {
        pending = nil
        switch install {
        case .config(let url):
            subscriptionURL = url.absoluteString
            await downloadSubscription()
        case .module(let url):
            moduleURL = url.absoluteString
            await downloadModule()
        }
    }

    /// A copy under a plain name in the temporary directory, for the share sheet.
    func shareCopy(of source: URL, as name: String) -> ShareItem? {
        let target = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: target)
        do {
            try FileManager.default.copyItem(at: source, to: target)
            return ShareItem(url: target)
        } catch {
            message = "导出失败：\(error.localizedDescription)"
            return nil
        }
    }

    func clearLog() {
        guard !connected else { message = "请先停止 VPN 再清空日志"; return }
        try? Data().write(to: AppGroup.logURL)
        try? Data().write(to: AppGroup.coreLogURL)
        refresh()
    }

    private func fetch(_ url: URL, agent: String?) async -> (Data, URLResponse)? {
        busy = true
        defer { busy = false }
        var request = URLRequest(url: url, timeoutInterval: 30)
        if let agent { request.setValue(agent, forHTTPHeaderField: "User-Agent") }
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                message = "下载失败：HTTP \(http.statusCode)"
                return nil
            }
            return (data, response)
        } catch {
            message = "下载失败：\(error.localizedDescription)"
            return nil
        }
    }

    private static func webURL(_ text: String) -> URL? {
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host != nil
        else { return nil }
        return url
    }

    /// The name a subscription gives itself in `Content-Disposition`, if any.
    private static func filename(_ response: URLResponse) -> String? {
        guard let header = (response as? HTTPURLResponse)?
            .value(forHTTPHeaderField: "Content-Disposition")
        else { return nil }
        for pattern in [#"filename\*=UTF-8''([^;]+)"#, #"filename="?([^";]+)"?"#] {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
                  let match = regex.firstMatch(in: header, range: NSRange(header.startIndex..., in: header)),
                  let range = Range(match.range(at: 1), in: header)
            else { continue }
            let name = String(header[range])
            return name.removingPercentEncoding ?? name
        }
        return nil
    }

    private static func describe(_ status: NEVPNStatus) -> String {
        switch status {
        case .invalid: return "未安装"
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
    @ObservedObject var model: ProbeModel
    @State private var picking = false
    @State private var importTarget = ImportTarget.profile
    @State private var share: ShareItem?

    var body: some View {
        NavigationStack {
            Form {
                if let message = model.message {
                    Section {
                        Text(message).font(.footnote)
                        Button("知道了") { model.message = nil }
                    }
                }
                if model.needsRestart { RestartBanner(model: model) }
                vpnSection
                if model.connected { GroupsSection(model: model) }
                if model.connected, model.runningMitm { MitmStatusSection(model: model) }
                profileSection
                moduleSection
                resultSection
                Section("日志（最近 40 行）") {
                    Text(model.log.isEmpty ? "还没有日志" : model.log)
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                }
            }
            .navigationTitle("FlClashHX Probe")
            .toolbar {
                ToolbarItem { if model.busy { ProgressView() } }
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.item]) { result in
            switch result {
            case .success(let url): model.importFile(url, as: importTarget)
            case .failure(let error): model.message = "选择文件失败：\(error.localizedDescription)"
            }
        }
        .sheet(item: $share) { item in ActivityView(items: [item.url]) }
        .alert(
            model.pending?.title ?? "",
            isPresented: Binding(
                get: { model.pending != nil },
                set: { if !$0 { model.pending = nil } }
            ),
            presenting: model.pending
        ) { install in
            Button("确认") { Task { await model.confirm(install) } }
            Button("取消", role: .cancel) { model.pending = nil }
        } message: { install in
            Text("来源：\(install.url.host ?? "")\n\(install.url.absoluteString)\n\n"
                + "配置和模块可以改变流量走向，开启 MITM 后模块还能解密和改写 HTTPS 内容。只导入你信任的来源。")
        }
        .onAppear { model.appear() }
    }

    private var vpnSection: some View {
        Section {
            LabeledContent("状态", value: model.status)
            Toggle("开启 MITM 和脚本", isOn: $model.mitm)
            Toggle("模拟证书版（不放宽内存上限）", isOn: $model.strict)
            if model.connected {
                Button("停止", role: .destructive) { model.stop() }
            } else {
                Button("启动") { Task { await model.start() } }
                    .disabled(!model.hasConfig)
            }
            Button("重新安装 VPN 配置") { Task { await model.install() } }
        } header: {
            Text("VPN")
        } footer: {
            Text("运行中改了 MITM 开关、模拟证书版或模块，要重启 VPN 才生效，上面会出现重启按钮。"
                + "模拟证书版不调高内存上限，内存上限是系统给扩展的值（约 50 MiB），MITM 用严格档限额。")
        }
    }

    private var profileSection: some View {
        Section {
            LabeledContent("当前配置", value: model.configName ?? "未导入")
            TextField("订阅链接（Clash 格式）", text: $model.subscriptionURL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button(model.configName == nil ? "下载订阅" : "下载 / 更新订阅") {
                Task { await model.downloadSubscription() }
            }
            .disabled(model.subscriptionURL.isEmpty || model.busy)
            Button("从文件导入配置") {
                importTarget = .profile
                picking = true
            }
            Button("从剪贴板导入（链接或 YAML）") { Task { await model.pasteFromClipboard() } }
        } header: {
            Text("配置")
        } footer: {
            Text("导入的配置原样保留；DNS、端口和 MITM 内存限制由探路版统一覆盖，保证测量结果可比。")
        }
    }

    private var moduleSection: some View {
        Section {
            ForEach(model.modules) { module in
                VStack(alignment: .leading) {
                    Text(module.name)
                    Text(module.url).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .onDelete { model.removeModules(at: $0) }
            TextField("模块链接（Surge / Loon / 圈X）", text: $model.moduleURL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("添加模块") { Task { await model.downloadModule() } }
                .disabled(model.moduleURL.isEmpty || model.busy)
            Button("从文件导入模块") {
                importTarget = .module
                picking = true
            }
            Button("导出 MITM 证书") {
                share = model.shareCopy(of: AppGroup.caURL, as: "FlClashHX-Probe-CA.crt")
                model.message = "证书安装步骤：\n" + ProbeModel.caSteps
            }
            .disabled(!model.hasCA)
        } header: {
            Text("MITM 模块")
        } footer: {
            Text("模块只在开启 MITM 时生效，左滑可删除。证书在第一次开启 MITM 启动后生成。\n"
                + ProbeModel.caSteps)
        }
    }

    private var resultSection: some View {
        Section {
            LabeledContent("内存上限", value: model.limitLine ?? "—")
            LabeledContent("内存预算", value: model.budgetLine ?? "—")
            LabeledContent("内存峰值", value: model.peak.map { String(format: "%.1f MiB", $0) } ?? "—")
            if let failure = model.failure {
                Text("最近的错误：\(failure)").font(.footnote).foregroundStyle(.red)
            }
            Button("复制结果摘要") {
                UIPasteboard.general.string = model.summaryText
                model.message = "结果摘要已复制，可以直接粘贴发回"
            }
            Button("分享完整日志") {
                share = model.shareCopy(of: AppGroup.logURL, as: "probe.log")
            }
            Button("分享内核日志") {
                share = model.shareCopy(of: AppGroup.coreLogURL, as: "core.log")
                model.message = "内核日志里有访问过的域名和订阅、节点的服务器地址，只发给信任的人"
            }
            Button("清空日志", role: .destructive) { model.clearLog() }
                .disabled(model.connected)
        } header: {
            Text("测量结果（本次启动）")
        }
    }
}

struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
