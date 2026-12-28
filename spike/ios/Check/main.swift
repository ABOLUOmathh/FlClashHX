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

func expect(_ got: String, _ want: String) {
    guard got != want else { return }
    FileHandle.standardError.write(Data("expected \(want)\n     got \(got)\n".utf8))
    exit(1)
}

func expect(_ holds: Bool, _ what: String) {
    guard !holds else { return }
    FileHandle.standardError.write(Data("expected \(what)\n".utf8))
    exit(1)
}

expect(
    LogLinks.redacted("[MITM] script youtube.response skips https://youtubei.googleapis.com/youtubei/v1/browse?key=k1&id=9: its body"),
    "[MITM] script youtube.response skips https://youtubei.googleapis.com/youtubei/v1/browse?…: its body"
)
expect(
    LogLinks.redacted("[MITM] REJECT-200 https://i.ytimg.com/vi/AbC123xyz/hqdefault.jpg (match url-rewrite/^x)"),
    "[MITM] REJECT-200 https://i.ytimg.com/vi/… (match url-rewrite/^x)"
)
expect(
    LogLinks.redacted("[MITM] script a answered https://user:pw@a.test/youtubei/v1/player"),
    "[MITM] script a answered https://a.test/youtubei/v1/player"
)
expect(
    LogLinks.redacted("fetch https://user:pw@sub.example.com/api/v1/client/subscribe?token=t done"),
    "fetch https://sub.example.com/… done"
)
expect(LogLinks.redacted("dial example.com:443"), "dial example.com:443")

let record = RunningSettings(mitm: true, strict: false, modules: [module])
expect(record.matches(mitm: true, strict: false, modules: [module]), "a record to match the settings it was made from")
expect(!record.matches(mitm: false, strict: false, modules: [module]), "a record of MITM on to differ from MITM off")
expect(!record.matches(mitm: true, strict: true, modules: [module]), "a record to differ once strict is turned on")
expect(!record.matches(mitm: true, strict: false, modules: []), "a record to differ once a module is removed")
expect(
    RunningSettings(mitm: false, strict: false, modules: []).matches(mitm: false, strict: false, modules: [module]),
    "modules to make no difference with MITM off"
)
