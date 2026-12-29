import Foundation

/// [code] is one of a fixed set the app reads back to name the failure in the user's language.
struct TunnelFailure: Error, CustomStringConvertible {
  let code: String
  let description: String
  init(_ code: String, _ description: String) {
    self.code = code
    self.description = description
  }
}

/// The tunnel's own JSON-RPC session with the core in this process.
final class TunnelCore {
  private let lock = NSLock()
  private var session: UInt64 = 0
  private var nextId = 1
  private var pending: [Int: CheckedContinuation<Any, Error>] = [:]

  func open() throws {
    let context = Unmanaged.passRetained(self).toOpaque()
    session = concord_open_callback(
      { context, data, length in
        guard let context, let data else { return true }
        let core = Unmanaged<TunnelCore>.fromOpaque(context).takeUnretainedValue()
        core.deliver(Data(bytes: data, count: length))
        return true
      },
      context,
      { context in
        guard let context else { return }
        Unmanaged<TunnelCore>.fromOpaque(context).release()
      })
    if session == 0 { throw TunnelFailure("core_open", "concord_open_callback returned 0") }
  }

  func close() {
    if session != 0 { concord_close(session) }
    session = 0
  }

  @discardableResult
  func call(_ method: String, _ params: [String: Any], timeout: TimeInterval = 30)
    async throws -> Any
  {
    let id = locked { () -> Int in
      defer { nextId += 1 }
      return nextId
    }
    let body: [String: Any] = ["jsonrpc": "2.0", "id": id, "method": method, "params": params]
    let data = try JSONSerialization.data(withJSONObject: body)
    return try await withCheckedThrowingContinuation { continuation in
      locked { pending[id] = continuation }
      let sent = data.withUnsafeBytes { raw in
        concord_send(session, raw.bindMemory(to: UInt8.self).baseAddress, data.count)
      }
      if sent == 0 {
        finish(id, .failure(TunnelFailure("rpc", "\(method): the core took no request")))
        return
      }
      DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in
        self?.finish(id, .failure(TunnelFailure("rpc", "\(method): no answer in \(Int(timeout))s")))
      }
    }
  }

  private func deliver(_ data: Data) {
    guard let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let id = message["id"] as? Int
    else { return }
    if let error = message["error"] as? [String: Any] {
      let code = error["code"] ?? "?"
      let text = error["message"] ?? "?"
      finish(id, .failure(TunnelFailure("rpc", "rpc error \(code): \(text)")))
    } else {
      finish(id, .success(message["result"] ?? NSNull()))
    }
  }

  private func finish(_ id: Int, _ result: Result<Any, Error>) {
    let continuation = locked { pending.removeValue(forKey: id) }
    continuation?.resume(with: result)
  }

  private func locked<T>(_ body: () -> T) -> T {
    lock.lock()
    defer { lock.unlock() }
    return body()
  }
}
