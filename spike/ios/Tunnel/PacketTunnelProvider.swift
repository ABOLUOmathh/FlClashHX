import NetworkExtension
import Security

final class PacketTunnelProvider: NEPacketTunnelProvider {
    private static let mtu = 9000
    private static let address = "172.19.0.1"
    private static let dns = "172.19.0.2"
    /// The core gives a geo download 90 s and takes up to two rounds of them during an apply.
    private static let applyTimeout: TimeInterval = 200

    private var sampler: MemorySampler?
    private var core: CoreSession?
    private let coreLog = CoreLog()

    override func startTunnel(
        options: [String: NSObject]?,
        completionHandler: @escaping (Error?) -> Void
    ) {
        let mitm = (options?["mitm"] as? NSNumber)?.boolValue ?? false
        let strict = (options?["strict"] as? NSNumber)?.boolValue ?? false
        ProbeLog.write("---- tunnel start \(Date()) pid=\(getpid()) mitm=\(mitm) strict=\(strict)")
        let modules = mitm ? ProbeModules.load() : []
        RunningSettings(mitm: mitm, strict: strict, modules: modules).write()
        Task {
            do {
                try await run(mitm: mitm, strict: strict, modules: modules)
                ProbeLog.write("tunnel up")
                completionHandler(nil)
            } catch {
                ProbeLog.write("start failed: \(error)")
                completionHandler(error)
            }
        }
    }

    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        Task {
            let reply = await answer(messageData)
            completionHandler?(try? JSONSerialization.data(withJSONObject: reply))
        }
    }

    private static let appMethods: Set<String> = [
        "proxy.groups", "proxy.select", "delay.test", "mitm.moduleStatus", "mitm.fetchModule",
    ]
    private static let probeMethods: Set<String> = ["probe.caTrust", "probe.moduleProblems"]

    private func answer(_ message: Data) async -> [String: Any] {
        guard let request = try? JSONSerialization.jsonObject(with: message) as? [String: Any],
              let method = request["method"] as? String,
              Self.appMethods.contains(method) || Self.probeMethods.contains(method)
        else { return ["error": "不支持的请求"] }
        guard let core else { return ["error": "内核还没启动"] }
        let params = request["params"] as? [String: Any] ?? [:]
        if method == "probe.caTrust" { return await CATrust.check(core) }
        if method == "probe.moduleProblems" {
            return await ModuleProblems.check(core, name: params["name"] as? String)
        }
        do {
            let result = try await core.call(method, params)
            if method == "proxy.select", let group = params["group"] as? String,
               let proxy = params["proxy"] as? String {
                ProbeSelections.record(group: group, proxy: proxy)
                ProbeLog.write("select \(group) -> \(proxy)")
                // FlClash's default: connections already open would stay on the old node.
                _ = try? await core.call("connection.close", ["all": true])
            }
            return ["result": result]
        } catch {
            return ["error": String(describing: error)]
        }
    }

    override func stopTunnel(
        with reason: NEProviderStopReason,
        completionHandler: @escaping () -> Void
    ) {
        ProbeLog.write("stop reason=\(reason.rawValue) footprint=\(MemorySampler.footprint() >> 20)MiB")
        RunningSettings.clear()
        Task {
            if let core { _ = try? await core.call("engine.stop", [:], timeout: 3) }
            ProbeLog.write("stopped, exiting")
            completionHandler()
            // A core left running in this process could hold the next start back.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { exit(0) }
        }
    }

    private func run(mitm: Bool, strict: Bool, modules: [ProbeModule]) async throws {
        let sampler = MemorySampler(logURL: AppGroup.logURL)
        self.sampler = sampler

        var options = ConcordIosOptions()
        if strict {
            ProbeLog.write("limit kept by the system (strict) readBack=\(MemoryLimit.current())")
        } else {
            let limit = MemoryLimit.raise(toMiB: 200)
            ProbeLog.write("limit requested=\(limit.requested) result=\(limit.result) readBack=\(limit.readBack)")
            if limit.readBack >= 100 {
                options.memory_limit = UInt64(limit.readBack - 16) << 20
                options.memory_safety_margin = 8 << 20
            }
        }
        let shownLimit = options.memory_limit == 0 ? UInt64(44) << 20 : options.memory_limit
        let shownMargin = options.memory_safety_margin == 0 ? UInt64(6) << 20 : options.memory_safety_margin
        ProbeLog.write("budget limit=\(shownLimit) margin=\(shownMargin)")
        sampler.start(every: 2)

        NetCheck.udpDNS("114.114.114.114", label: "before-routes")
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
        let ipv4 = NEIPv4Settings(addresses: [Self.address], subnetMasks: ["255.255.255.252"])
        ipv4.includedRoutes = [NEIPv4Route.default()]
        settings.ipv4Settings = ipv4
        settings.dnsSettings = NEDNSSettings(servers: [Self.dns])
        settings.mtu = NSNumber(value: Self.mtu)
        try await setTunnelNetworkSettings(settings)
        NetCheck.udpDNS("114.114.114.114", label: "after-routes")

        guard let fd = TunnelFD.find() else {
            ProbeLog.write("utun not found in \(TunnelFD.scanned.lowerBound)...\(TunnelFD.scanned.upperBound)")
            throw NEVPNError(.configurationInvalid)
        }
        ProbeLog.write("utun fd=\(fd)")

        options.mitm = mitm ? 1 : 0
        guard concord_start(&options) == 0 else { throw ProbeError("concord_start failed") }
        ProbeLog.write("concord_start ok mitm=\(mitm)")

        let core = CoreSession()
        try core.open()
        self.core = core
        try await step(core, "core.hello", [
            "protocol": ["min": 1, "max": 1],
            "client": ["name": "probe", "version": "0"],
        ])
        GeoData.install(into: AppGroup.container)
        try await step(core, "core.init", ["home": AppGroup.container.path])
        coreLog.open()
        await coreLog.watch(core, level: "debug")

        guard FileManager.default.fileExists(atPath: AppGroup.configURL.path) else {
            ProbeLog.write("config missing")
            throw ProbeError("config.yaml is not in the app group")
        }
        if mitm { await prepareCertificate(core) }
        ProbeLog.write("modules=\(modules.map(\.name))")
        let selection = ProbeSelections.current()
        ProbeLog.write("selection groups=\(selection.count)")
        if mitm {
            let limits = ProbeProfile.limits(budget: options.memory_limit)
            ProbeLog.write("mitm limits \(limits["max-body-size"] ?? 0)/\(limits["body-buffer"] ?? 0)/\(limits["script-memory"] ?? 0)")
        }
        try await apply(
            core,
            ProbeProfile.applyParams(
                mitm: mitm, modules: modules, selection: selection, budget: options.memory_limit
            )
        )

        let handle = concord_adopt_fd(fd)
        guard handle != 0 else { throw ProbeError("concord_adopt_fd returned 0") }
        try await step(core, "tun.start", [
            "source": ["kind": "inherited", "handle": handle],
            "mtu": Self.mtu,
            "address": ["\(Self.address)/30"],
            "dns": [Self.dns],
        ])
        try await step(core, "engine.start", [:])
        coreLog.tunnelUp()
        Task { [coreLog] in
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            await coreLog.watch(core, level: "info")
        }
        if mitm, !FileManager.default.fileExists(atPath: AppGroup.caURL.path) {
            await prepareCertificate(core)
        }
        if !modules.isEmpty {
            Task { await ModuleRetry.watch(core) }
        }
    }

    /// Makes the CA on the first MITM run and leaves a copy of its certificate for the app;
    /// a failure is logged and the run goes on, so the memory numbers still come in.
    private func prepareCertificate(_ core: CoreSession) async {
        do {
            var pem = Self.pem(try await core.call("mitm.certificate", [:]))
            if pem == nil {
                pem = Self.pem(try await core.call("mitm.generateCertificate", [:]))
                ProbeLog.write("mitm certificate generated")
            }
            guard let pem else { throw ProbeError("no certificate in the answer") }
            try Data(pem.utf8).write(to: AppGroup.caURL, options: .atomic)
            ProbeLog.write("mitm certificate ready")
        } catch {
            ProbeLog.write("mitm certificate failed: \(error)")
        }
    }

    private static func pem(_ answer: Any) -> String? {
        guard let object = answer as? [String: Any] else { return nil }
        if let pem = object["pem"] as? String { return pem }
        return (object["certificate"] as? [String: Any])?["pem"] as? String
    }

    private func apply(_ core: CoreSession, _ params: [String: Any]) async throws {
        let started = Date()
        let ticker = Task { [coreLog] in
            while !Task.isCancelled {
                let waited = Int(Date().timeIntervalSince(started))
                if let file = coreLog.geoFile {
                    ProbeLog.write("stage geo \(waited)s \(file)")
                } else {
                    ProbeLog.write("stage apply \(waited)s")
                }
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
        defer { ticker.cancel() }
        try await step(core, "config.apply", params, timeout: Self.applyTimeout)
    }

    private func step(
        _ core: CoreSession,
        _ method: String,
        _ params: [String: Any],
        timeout: TimeInterval = 30
    ) async throws {
        do {
            let result = try await core.call(method, params, timeout: timeout)
            ProbeLog.write("\(method) ok \(String(describing: result).prefix(200))")
        } catch {
            ProbeLog.write("\(method) failed: \(error)")
            throw error
        }
    }
}
