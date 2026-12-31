import Foundation

func check(
  _ name: String, _ identity: AppIdentity, group: String, keychain: String?, derived: Bool
) {
  guard identity.appGroup == group, identity.keychainGroup == keychain,
    identity.derived == derived
  else {
    print("app identity: \(name) failed: \(identity)")
    exit(1)
  }
}

check(
  "signed group",
  AppIdentity.resolve(
    groups: ["group.a.b"], keychainGroups: ["T.a.b"], bundleID: "a.b", opens: { _ in true }),
  group: "group.a.b", keychain: "T.a.b", derived: false)
check(
  "extension derives the app's group",
  AppIdentity.resolve(
    groups: nil, keychainGroups: nil, bundleID: "a.b.tunnel", opens: { _ in false }),
  group: "group.a.b", keychain: nil, derived: true)
check(
  "first group that opens",
  AppIdentity.resolve(
    groups: ["x.other", "group.dead", "group.live"], keychainGroups: nil, bundleID: "a.b",
    opens: { $0 == "group.live" }),
  group: "group.live", keychain: nil, derived: false)
check(
  "no group opens: first group",
  AppIdentity.resolve(
    groups: ["group.one", "group.two"], keychainGroups: nil, bundleID: "a.b",
    opens: { _ in false }),
  group: "group.one", keychain: nil, derived: false)
check(
  "no group entry",
  AppIdentity.resolve(
    groups: ["x.other"], keychainGroups: nil, bundleID: "a.b", opens: { _ in true }),
  group: "group.a.b", keychain: nil, derived: true)
guard AppIdentity.appBundleID("a.b.tunnel") == "a.b", AppIdentity.appBundleID("a.b") == "a.b"
else {
  print("app identity: appBundleID failed")
  exit(1)
}
func expect(_ name: String, _ ok: Bool) {
  guard ok else {
    print("app identity: \(name) failed")
    exit(1)
  }
}

func signature(_ plist: String) -> Data {
  Data([0xcf, 0xfa, 0xed, 0xfe]) + Data("<?xml version=\"1.0\"?><plist><dict/></plist>".utf8)
    + Data(repeating: 0, count: 64) + Data([0xfa, 0xde, 0x71, 0x71]) + Data(plist.utf8)
    + Data(repeating: 0, count: 32)
}

let entitlements = """
  <?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>\
  <key>application-identifier</key><string>T.a.b.tunnel</string>\
  <key>com.apple.security.application-groups</key><array><string>group.other</string></array>\
  </dict></plist>
  """
expect(
  "groups from the signature",
  AppIdentity.signedGroups(in: signature(entitlements)) == ["group.other"])
expect(
  "a signature naming no group",
  AppIdentity.signedGroups(
    in: signature(
      "<?xml version=\"1.0\"?><plist><dict><key>application-identifier</key><string>T.a</string></dict></plist>"
    )) == [])
expect("no entitlements", AppIdentity.signedGroups(in: Data(repeating: 7, count: 256)) == nil)
expect(
  "a plist that is not the entitlements",
  AppIdentity.signedGroups(
    in: Data("<?xml version=\"1.0\"?><plist><dict><key>k</key><string>v</string></dict></plist>".utf8)
  ) == nil)

var askedKeychain = false
let fromFile = SharedToken.pick(
  file: "f", keychain: { askedKeychain = true; return "k" }, fresh: { "n" })
expect(
  "the token file wins over a keychain that differs",
  fromFile.token == "f" && !fromFile.writeFile && !askedKeychain)
let seeded = SharedToken.pick(file: nil, keychain: { "k" }, fresh: { "n" })
expect("the keychain seeds a missing file", seeded.token == "k" && seeded.writeFile)
let fresh = SharedToken.pick(file: nil, keychain: { nil }, fresh: { "n" })
expect("a fresh token goes to the file", fresh.token == "n" && fresh.writeFile)
print("app identity: ok")
