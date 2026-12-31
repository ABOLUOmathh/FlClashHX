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
print("app identity: ok")
