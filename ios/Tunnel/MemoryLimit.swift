import Darwin
import Foundation

/// A higher jetsam limit, which only the private memorystatus entitlement may ask for.
enum MemoryLimit {
  static let requestedMiB: Int32 = 200
  private static let setTaskLimit: UInt32 = 6
  private static let setProperties: UInt32 = 7
  private static let getProperties: UInt32 = 8

  static func raise() -> (result: Int32, readBack: Int32) {
    let pid = getpid()
    var result = memorystatus_control(setTaskLimit, pid, UInt32(requestedMiB), nil, 0)
    if result != 0 || readBack(pid) < requestedMiB {
      var wanted = flclash_memlimit_properties_t(
        memlimit_active: requestedMiB, memlimit_active_attr: 0,
        memlimit_inactive: requestedMiB, memlimit_inactive_attr: 0)
      let second = memorystatus_control(
        setProperties, pid, 0, &wanted, MemoryLayout<flclash_memlimit_properties_t>.size)
      if second == 0 { result = 0 }
    }
    return (result, readBack(pid))
  }

  static func current() -> Int32 { readBack(getpid()) }

  private static func readBack(_ pid: Int32) -> Int32 {
    var current = flclash_memlimit_properties_t()
    let status = memorystatus_control(
      getProperties, pid, 0, &current, MemoryLayout<flclash_memlimit_properties_t>.size)
    return status == 0 ? current.memlimit_active : -1
  }
}

/// The footprint jetsam judges, logged each minute and on each pressure event;
/// the peak also goes to memory.json. The system resets the limit to 50 MiB.
final class MemoryWatch {
  private static let holdEvery: TimeInterval = 5
  private static let traceEvery: TimeInterval = 0.25
  private static let traceFor: TimeInterval = 10
  private let queue = DispatchQueue(label: "flclashhx.tunnel.memory")
  private var timer: DispatchSourceTimer?
  private var hold: DispatchSourceTimer?
  private var trace: DispatchSourceTimer?
  private var traced: UInt64 = 0
  private var pressure: DispatchSourceMemoryPressure?
  private var peak: UInt64 = 0
  private var lastRaise = ""

  static func footprint() -> UInt64 { vmInfo()?.phys_footprint ?? 0 }

  /// The kernel's peak also holds the spikes between two samples.
  static func lifetimePeak() -> UInt64 {
    UInt64(max(vmInfo()?.ledger_phys_footprint_peak ?? 0, 0))
  }

  private static func vmInfo() -> task_vm_info_data_t? {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(
      MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let status = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
      }
    }
    return status == KERN_SUCCESS ? info : nil
  }

  func start(onPressure: @escaping (Int32) -> Void) {
    let timer = DispatchSource.makeTimerSource(queue: queue)
    timer.schedule(deadline: .now(), repeating: 60)
    timer.setEventHandler { [weak self] in self?.sample("") }
    timer.resume()
    self.timer = timer
    let hold = DispatchSource.makeTimerSource(queue: queue)
    hold.schedule(deadline: .now() + Self.holdEvery, repeating: Self.holdEvery)
    hold.setEventHandler { [weak self] in self?.holdLimit() }
    hold.resume()
    self.hold = hold
    let pressure = DispatchSource.makeMemoryPressureSource(
      eventMask: [.warning, .critical], queue: queue)
    pressure.setEventHandler { [weak self, weak pressure] in
      guard let event = pressure?.data else { return }
      let level: Int32 = event.contains(.critical) ? 3 : 2
      self?.holdLimit()
      onPressure(level)
      self?.sample(" pressure=\(level)")
    }
    pressure.resume()
    self.pressure = pressure
  }

  func stop() {
    queue.sync {
      timer?.cancel()
      hold?.cancel()
      trace?.cancel()
      pressure?.cancel()
      timer = nil
      hold = nil
      trace = nil
      pressure = nil
      peak = max(peak, Self.lifetimePeak())
    TunnelLog.write("memory final peak=\(peak >> 20) limit=\(MemoryLimit.current())")
    }
  }

  /// The system lowers the limit just after up, as the app's first calls land.
  func tunnelUp() {
    for delay in [0, 0.2, 1] {
      queue.asyncAfter(deadline: .now() + delay) { [weak self] in self?.holdLimit() }
    }
    let trace = DispatchSource.makeTimerSource(queue: queue)
    trace.schedule(deadline: .now(), repeating: Self.traceEvery)
    let until = Date().addingTimeInterval(Self.traceFor)
    trace.setEventHandler { [weak self] in self?.traceStep(until: until) }
    trace.resume()
    queue.async { self.trace = trace }
  }

  private func traceStep(until: Date) {
    guard Date() < until else {
      trace?.cancel()
      trace = nil
      return
    }
    let now = Self.footprint()
    let moved = now > traced ? now - traced : traced - now
    guard moved >= 4 << 20 else { return }
    traced = now
    TunnelLog.write("memory step footprint=\(now >> 20) limit=\(MemoryLimit.current())")
  }

  private func holdLimit() {
    let seen = MemoryLimit.current()
    guard seen >= 0, seen < MemoryLimit.requestedMiB else {
      lastRaise = ""
      return
    }
    let raised = MemoryLimit.raise()
    let report = "result=\(raised.result) readBack=\(raised.readBack)"
    if report != lastRaise {
      TunnelLog.write("memory limit reset by the system to \(seen); raised again \(report)")
    }
    lastRaise = report
  }

  private func sample(_ suffix: String) {
    let now = Self.footprint()
    let limit = MemoryLimit.current()
    let highest = max(now, Self.lifetimePeak())
    if highest > peak {
      peak = highest
      writePeak(limit: limit)
    }
    TunnelLog.write("memory footprint=\(now >> 20) peak=\(peak >> 20) limit=\(limit)\(suffix)")
  }

  private func writePeak(limit: Int32) {
    guard let file = SharedAccess.container?.appendingPathComponent("home/ios/memory.json")
    else { return }
    let record: [String: Any] = [
      "peak_mib": Int(peak >> 20), "limit_mib": Int(limit),
      "at": ISO8601DateFormatter().string(from: Date()),
    ]
    guard let data = try? JSONSerialization.data(withJSONObject: record) else { return }
    try? FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? data.write(to: file, options: .atomic)
  }
}
