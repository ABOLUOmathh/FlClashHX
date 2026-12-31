/// The file in the app group is the one token both sides share: a resign can
/// give the app and the tunnel different keychain groups, never different
/// app groups that still work. The keychain is read only to seed a missing
/// file, so an install that kept its token there keeps it.
enum SharedToken {
  static func pick(
    file: String?, keychain: () -> String?, fresh: () -> String
  ) -> (token: String, writeFile: Bool) {
    if let file { return (file, false) }
    return (keychain() ?? fresh(), true)
  }
}
