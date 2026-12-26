import Foundation

/// The user's own profile, imported as it came, with what the probe needs laid over it: no
/// listener or controller of the profile's own, resolvers that do not loop back into the
/// tunnel, and, with MITM on, the bounded limits and the imported modules. Measuring stays
/// the same whatever was imported.
enum ProbeProfile {
    /// The whole `config.apply` request: `ApplySource::Compose` is externally tagged and
    /// holds the recipe in its own `compose` field, hence the key twice.
    static func applyParams(
        mitm: Bool,
        modules: [ProbeModule],
        selection: [String: String]
    ) -> [String: Any] {
        let compose: [String: Any] = [
            "compose": compose(mitm: mitm, modules: modules),
            "selection": selection,
        ]
        return ["source": ["compose": compose]]
    }

    private static func compose(mitm: Bool, modules: [ProbeModule]) -> [String: Any] {
        var patch: [[String: Any]] = closed.map { path, value in
            ["op": "replace", "path": path, "value": value]
        }
        patch += [
            ["op": "delete", "path": "/tun"],
            ["op": "delete", "path": "/tls/custom-certificates"],
            // mihomo also reads the misspelling, so both go.
            ["op": "delete", "path": "/tls/custom-certifactes"],
            ["op": "replace", "path": "/dns", "value": dns],
        ]
        if mitm {
            patch.append([
                "op": "merge",
                "path": "/mitm",
                "value": [
                    "enable": true,
                    "decrypt-tls": true,
                    "limits": limits,
                    "modules": modules.map { ["name": $0.name, "text": $0.text] },
                ] as [String: Any],
            ])
        }
        // Off, the core's own list takes the profile's inbounds, system changes and
        // certificates out as well; the patch above repeats them for what that list leaves.
        let source: [String: Any] = [
            "path": AppGroup.configURL.path, "inbounds": false, "system": false,
        ]
        return ["source": source, "patch": patch]
    }

    /// What a subscription could open or change beyond its own nodes, closed the way
    /// FlClashHX's sanitizeSubscriptionConfig and _applyControlAndInbound close it: no port,
    /// inbound or controller the profile names, and no interface or mark bound to its dials.
    private static let closed: [(String, Any)] = [
        ("/mixed-port", 0),
        ("/port", 0),
        ("/socks-port", 0),
        ("/redir-port", 0),
        ("/tproxy-port", 0),
        ("/allow-lan", false),
        ("/listeners", [Any]()),
        ("/tunnels", [Any]()),
        ("/ss-config", ""),
        ("/vmess-config", ""),
        ("/tuic-server", ["enable": false]),
        ("/iptables", ["enable": false]),
        ("/external-controller", ""),
        ("/external-controller-tls", ""),
        ("/external-controller-unix", ""),
        ("/external-controller-pipe", ""),
        ("/secret", ""),
        ("/external-ui", ""),
        ("/external-ui-url", ""),
        ("/interface-name", ""),
        ("/routing-mark", 0),
    ]

    private static let dns: [String: Any] = [
        "enable": true,
        "ipv6": false,
        "enhanced-mode": "fake-ip",
        "fake-ip-range": "198.18.0.1/16",
        "default-nameserver": ["223.5.5.5", "119.29.29.29"],
        "nameserver": ["https://223.5.5.5/dns-query", "https://doh.pub/dns-query"],
    ]

    /// Every limit is set: zero or less would fall back to the desktop defaults.
    private static let limits: [String: Any] = [
        "script-concurrency": 1,
        "max-body-size": 1_048_576,
        "body-buffer": 2_097_152,
        "script-memory": 16_777_216,
        "certificate-cache": 64,
        "max-sessions": 64,
        "capture-entries": 1,
        "capture-bytes": 65536,
    ]
}
