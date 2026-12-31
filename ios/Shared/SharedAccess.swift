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

  static func token() throws -> String {
    guard let container else { throw Failure.noAppGroup }
    let path = container.appendingPathComponent(fileName).path
    let keychainGroup = AppIdentity.current.keychainGroup
    let choice = SharedToken.pick(
      file: readFile(path), keychain: { keychainGroup.flatMap(keychainToken) }, fresh: generate)
    return try choice.writeFile ? writeFile(path, choice.token) : choice.token
  }

  private static func query(_ keychainGroup: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
      kSecAttrAccessGroup as String: keychainGroup,
    ]
  }

  private static func keychainToken(_ keychainGroup: String) -> String? {
    var read = query(keychainGroup)
    read[kSecReturnData as String] = true
    var item: CFTypeRef?
    guard SecItemCopyMatching(read as CFDictionary, &item) == errSecSuccess,
      let data = item as? Data, let token = String(data: data, encoding: .utf8), valid(token)
    else { return nil }
    return token
  }

  /// Whichever side writes first wins; the other reads what it wrote.
  private static func writeFile(_ path: String, _ token: String) throws -> String {
    let fd = open(path, O_CREAT | O_EXCL | O_WRONLY, 0o600)
    if fd < 0 {
      if errno == EEXIST, let stored = readFile(path) { return stored }
      throw Failure.noToken("file errno \(errno)")
    }
    defer { close(fd) }
    let bytes = Array(token.utf8)
    guard write(fd, bytes, bytes.count) == bytes.count else {
      unlink(path)
      throw Failure.noToken("short write")
    }
    return token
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
