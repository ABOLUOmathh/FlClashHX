import Darwin
import Foundation
import Security

/// The tunnel core's socket and the token both sides prove; built into both targets.
enum SharedAccess {
  static var appGroup: String { AppIdentity.current.appGroup }
  /// sockaddr_un holds 104 bytes with the terminator.
  static let socketLimit = 103

  private static let service = "concord-ipc"
  private static let account = "token"
  private static let fileName = ".ipc-token"

  enum Failure: Error {
    case noAppGroup
    case noToken(String)
  }

  static var container: URL? {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
  }

  static var socketPath: String? {
    guard let path = container?.appendingPathComponent("c.sock").path,
      path.utf8.count <= socketLimit
    else { return nil }
    return path
  }

  /// The keychain's token, made on first use; a file in the app group when the
  /// keychain refuses or the signature names no keychain group.
  static func token() throws -> String {
    guard let keychainGroup = AppIdentity.current.keychainGroup else {
      return try fileToken(after: errSecMissingEntitlement)
    }
    switch keychainToken(keychainGroup) {
    case .found(let token):
      return token
    case .refused(let status):
      return try fileToken(after: status)
    }
  }

  private enum Stored {
    case found(String)
    case refused(OSStatus)
  }

  private static func query(_ keychainGroup: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
      kSecAttrAccessGroup as String: keychainGroup,
    ]
  }

  private static func keychainToken(_ keychainGroup: String) -> Stored {
    var read = query(keychainGroup)
    read[kSecReturnData as String] = true
    var item: CFTypeRef?
    let status = SecItemCopyMatching(read as CFDictionary, &item)
    if status == errSecSuccess, let data = item as? Data,
      let token = String(data: data, encoding: .utf8), valid(token)
    {
      return .found(token)
    }
    guard status == errSecItemNotFound else { return .refused(status) }
    let fresh = generate()
    var add = query(keychainGroup)
    add[kSecValueData as String] = Data(fresh.utf8)
    add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
    let added = SecItemAdd(add as CFDictionary, nil)
    if added == errSecSuccess { return .found(fresh) }
    // The other side wrote one first.
    if added == errSecDuplicateItem { return keychainToken(keychainGroup) }
    return .refused(added)
  }

  private static func fileToken(after status: OSStatus) throws -> String {
    guard let container else { throw Failure.noAppGroup }
    let path = container.appendingPathComponent(fileName).path
    if let token = readFile(path) { return token }
    let fresh = generate()
    let fd = open(path, O_CREAT | O_EXCL | O_WRONLY, 0o600)
    if fd < 0 {
      if errno == EEXIST, let token = readFile(path) { return token }
      throw Failure.noToken("keychain \(status), file errno \(errno)")
    }
    defer { close(fd) }
    let bytes = Array(fresh.utf8)
    guard write(fd, bytes, bytes.count) == bytes.count else {
      unlink(path)
      throw Failure.noToken("keychain \(status), short write")
    }
    return fresh
  }

  private static func readFile(_ path: String) -> String? {
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
    let token = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return valid(token) ? token : nil
  }

  private static func generate() -> String {
    var bytes = [UInt8](repeating: 0, count: 16)
    if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) != errSecSuccess {
      arc4random_buf(&bytes, bytes.count)
    }
    return bytes.map { String(format: "%02x", $0) }.joined()
  }

  private static func valid(_ token: String) -> Bool {
    token.utf8.count == 32 && token.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
  }
}
