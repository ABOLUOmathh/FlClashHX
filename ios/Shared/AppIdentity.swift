import Foundation

/// A resigning tool renames both groups, so neither is written into the code.
struct AppIdentity: CustomStringConvertible {
  let appGroup: String
  let keychainGroup: String?
  let derived: Bool

  var description: String {
    "group=\(appGroup) keychain=\(keychainGroup ?? "none") derived=\(derived)"
  }

  static func resolve(
    groups: [String]?, keychainGroups: [String]?, bundleID: String, opens: (String) -> Bool
  ) -> AppIdentity {
    let keychain = keychainGroups?.first
    let named = (groups ?? []).filter { $0.hasPrefix("group.") }
    if let group = named.first(where: opens) ?? named.first {
      return AppIdentity(appGroup: group, keychainGroup: keychain, derived: false)
    }
    return AppIdentity(
      appGroup: "group.\(appBundleID(bundleID))", keychainGroup: keychain, derived: true)
  }

  static func appBundleID(_ bundleID: String) -> String {
    bundleID.hasSuffix(".tunnel") ? String(bundleID.dropLast(".tunnel".count)) : bundleID
  }

  /// A binary's signature ends the file and keeps its entitlements as an XML plist.
  static func signedGroups(in binary: Data) -> [String]? {
    let tail = binary.suffix(4 << 20)
    guard let start = tail.range(of: Data("<?xml".utf8), options: .backwards),
      let end = tail.range(of: Data("</plist>".utf8), in: start.lowerBound..<tail.endIndex),
      let plist = try? PropertyListSerialization.propertyList(
        from: tail[start.lowerBound..<end.upperBound], format: nil) as? [String: Any],
      plist["application-identifier"] != nil
    else { return nil }
    return plist["com.apple.security.application-groups"] as? [String] ?? []
  }
}

#if os(iOS)
  import Darwin

  extension AppIdentity {
    static let current: AppIdentity = resolve(
      groups: entitlement("com.apple.security.application-groups"),
      keychainGroups: entitlement("keychain-access-groups"),
      bundleID: Bundle.main.bundleIdentifier ?? "",
      opens: { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil })

    private typealias CreateTask = @convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?
    private typealias CopyValue = @convention(c) (
      AnyObject, CFString, UnsafeMutablePointer<Unmanaged<CFError>?>?
    ) -> Unmanaged<CFTypeRef>?

    /// The SDK leaves SecTask out of its iOS headers; the symbols are in Security.
    private static func entitlement(_ key: String) -> [String]? {
      guard let create = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "SecTaskCreateFromSelf"),
        let copy = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "SecTaskCopyValueForEntitlement"),
        let task = unsafeBitCast(create, to: CreateTask.self)(nil)?.takeRetainedValue(),
        let value = unsafeBitCast(copy, to: CopyValue.self)(task, key as CFString, nil)?
          .takeRetainedValue()
      else { return nil }
      return value as? [String]
    }
  }
#endif
