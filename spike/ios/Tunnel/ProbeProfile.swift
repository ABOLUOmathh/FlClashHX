import Foundation

/// The user's own profile, imported as it came, with what the probe needs laid over it: no
/// listening port, resolvers that do not loop back into the tunnel, and, with MITM on, the
/// bounded limits and the imported modules. Measuring stays the same whatever was imported.
enum ProbeProfile {
    static func compose(mitm: Bool, modules: [ProbeModule]) -> [String: Any] {
        var patch: [[String: Any]] = [
            ["op": "replace", "path": "/mixed-port", "value": 0],
            ["op": "delete", "path": "/tun"],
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
        return ["source": ["path": AppGroup.configURL.path], "patch": patch]
    }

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
