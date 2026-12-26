import Darwin
import Foundation

/// One DNS query over an unbound UDP socket, as the core's bootstrap resolver sends it, to see
/// whether the extension's own sockets reach the network once the tunnel's routes exist.
enum NetCheck {
    private static let query: [UInt8] = [
        0x12, 0x34, 0x01, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x06, 0x67, 0x69, 0x74, 0x68, 0x75, 0x62, 0x03, 0x63, 0x6f, 0x6d, 0x00,
        0x00, 0x01, 0x00, 0x01,
    ]

    static func udpDNS(_ server: String, label: String) {
        let started = Date()
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else {
            ProbeLog.write("netcheck \(label) socket failed errno=\(errno)")
            return
        }
        defer { close(fd) }
        var timeout = timeval(tv_sec: 3, tv_usec: 0)
        _ = setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(53).bigEndian
        _ = inet_pton(AF_INET, server, &address.sin_addr)
        let sent = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                sendto(fd, query, query.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard sent == query.count else {
            ProbeLog.write("netcheck \(label) dns \(server): send failed errno=\(errno)")
            return
        }
        let capacity = 512
        var buffer = [UInt8](repeating: 0, count: capacity)
        let received = recv(fd, &buffer, capacity, 0)
        let millis = Int(Date().timeIntervalSince(started) * 1000)
        if received > 0 {
            ProbeLog.write("netcheck \(label) dns \(server): \(received) bytes in \(millis) ms")
        } else {
            ProbeLog.write("netcheck \(label) dns \(server): no answer in \(millis) ms errno=\(errno)")
        }
    }
}
