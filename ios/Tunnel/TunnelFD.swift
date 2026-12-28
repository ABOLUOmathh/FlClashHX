import Darwin

/// The utun descriptor's number differs between iOS versions, so each is asked.
enum TunnelFD {
  static let scanned: ClosedRange<Int32> = 0...1024
  private static let sysprotoControl: Int32 = 2
  private static let utunOptIfname: Int32 = 2

  static func find() -> Int32? {
    var name = [CChar](repeating: 0, count: 16)
    for fd in scanned {
      var length = socklen_t(name.count)
      if getsockopt(fd, sysprotoControl, utunOptIfname, &name, &length) == 0,
        String(cString: name).hasPrefix("utun")
      {
        return fd
      }
    }
    return nil
  }
}
