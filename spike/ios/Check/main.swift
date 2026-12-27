import Foundation

// Writes the config.apply requests the tunnel sends, one per round, for probe_apply.rs to
// read with the core's own types. Built on the macOS host with ProbeProfile.swift and what
// it needs.
let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let module = ProbeModule(
    name: "check",
    url: "https://example.com/check.sgmodule",
    text: "#!name=check\n[URL Rewrite]\n^https?://ad\\.example\\.com - reject\n"
)
let selection = ["Proxy": "node-a"]
let raised: UInt64 = 184 << 20
let rounds: [(String, [String: Any])] = [
    ("plain", ProbeProfile.applyParams(mitm: false, modules: [], selection: selection, budget: raised)),
    ("mitm", ProbeProfile.applyParams(mitm: true, modules: [module], selection: selection, budget: raised)),
    ("mitm-tight", ProbeProfile.applyParams(mitm: true, modules: [module], selection: selection, budget: 0)),
]
for (name, params) in rounds {
    let data = try JSONSerialization.data(withJSONObject: params, options: [.sortedKeys])
    try data.write(to: directory.appendingPathComponent("apply-\(name).json"))
}
