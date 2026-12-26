import Foundation

struct ProbeError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

/// One in-process JSON-RPC session with the core, over the callback ABI.
final class CoreSession {
    private let lock = NSLock()
    private var session: UInt64 = 0
    private var nextId = 1
    private var pending: [Int: CheckedContinuation<Any, Error>] = [:]
    private var watchers: [Int: ([[String: Any]]) -> Void] = [:]
    private let credits = DispatchQueue(label: "probe.credit")
    private static let credit = 8

    init() {}

    func open() throws {
        let context = Unmanaged.passRetained(self).toOpaque()
        session = concord_open_callback(
            { context, data, length in
                guard let context, let data else { return true }
                let me = Unmanaged<CoreSession>.fromOpaque(context).takeUnretainedValue()
                me.deliver(Data(bytes: data, count: length))
                return true
            },
            context,
            { context in
                guard let context else { return }
                Unmanaged<CoreSession>.fromOpaque(context).release()
            }
        )
        if session == 0 { throw ProbeError("concord_open_callback returned 0") }
    }

    func call(
        _ method: String,
        _ params: [String: Any],
        timeout: TimeInterval = 30,
        id given: Int? = nil
    ) async throws -> Any {
        let id = given ?? nextRequestId()
        let body: [String: Any] = ["jsonrpc": "2.0", "id": id, "method": method, "params": params]
        let data = try JSONSerialization.data(withJSONObject: body)
        return try await withCheckedThrowingContinuation { continuation in
            locked { pending[id] = continuation }
            let sent = data.withUnsafeBytes { raw in
                concord_send(session, raw.bindMemory(to: UInt8.self).baseAddress, data.count)
            }
            if sent == 0 {
                finish(id, .failure(ProbeError("\(method): concord_send returned 0")))
                return
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in
                self?.finish(id, .failure(ProbeError("\(method): no answer in \(Int(timeout))s")))
            }
        }
    }

    /// Opens a stream; each batch of its events goes to `onEvents` and is credited back.
    func watch(
        _ method: String,
        _ params: [String: Any],
        onEvents: @escaping ([[String: Any]]) -> Void
    ) async throws -> (id: Int, sub: Int) {
        let id = nextRequestId()
        var params = params
        params["credit"] = 0
        let opened = try await call(method, params, id: id)
        guard let sub = (opened as? [String: Any])?["sub"] as? Int else {
            throw ProbeError("\(method): no subscription in the answer")
        }
        locked { watchers[sub] = onEvents }
        notify("$/credit", ["sub": sub, "n": Self.credit])
        return (id, sub)
    }

    func cancel(_ watch: (id: Int, sub: Int)) {
        _ = locked { watchers.removeValue(forKey: watch.sub) }
        notify("$/cancel", ["id": watch.id])
    }

    private func notify(_ method: String, _ params: [String: Any]) {
        let body: [String: Any] = ["jsonrpc": "2.0", "method": method, "params": params]
        guard let data = try? JSONSerialization.data(withJSONObject: body) else { return }
        _ = data.withUnsafeBytes { raw in
            concord_send(session, raw.bindMemory(to: UInt8.self).baseAddress, data.count)
        }
    }

    private func nextRequestId() -> Int {
        locked { () -> Int in
            defer { nextId += 1 }
            return nextId
        }
    }

    private func deliver(_ data: Data) {
        guard let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }
        if message["method"] as? String == "$/event" {
            event(message["params"] as? [String: Any] ?? [:])
            return
        }
        guard let id = message["id"] as? Int else { return }
        if let error = message["error"] as? [String: Any] {
            let code = error["code"] ?? "?"
            let text = error["message"] ?? "?"
            finish(id, .failure(ProbeError("rpc error \(code): \(text)")))
        } else {
            finish(id, .success(message["result"] ?? NSNull()))
        }
    }

    /// The credit goes back off the core's delivery thread, which this callback runs on.
    private func event(_ params: [String: Any]) {
        guard let sub = params["sub"] as? Int, let handler = locked({ watchers[sub] }) else {
            return
        }
        handler(params["data"] as? [[String: Any]] ?? [])
        credits.async { [self] in notify("$/credit", ["sub": sub, "n": 1]) }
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
