import Darwin

/// The utun descriptor NetworkExtension opened for this tunnel; its number
/// differs between iOS versions, so it is found by asking each descriptor.
enum TunnelFD {
    static let scanned: ClosedRange<Int32> = 0...1024

    static func find() -> Int32? {
        var name = [CChar](repeating: 0, count: 16)
        for fd in scanned {
            var length = socklen_t(name.count)
            // SYSPROTO_CONTROL = 2, UTUN_OPT_IFNAME = 2
            if getsockopt(fd, 2, 2, &name, &length) == 0,
               String(cString: name).hasPrefix("utun") {
                return fd
            }
        }
        return nil
    }
}
