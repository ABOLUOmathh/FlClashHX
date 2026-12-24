import Darwin
import Foundation

/// Appends lines to the probe log and syncs each one, so the last sample
/// before a jetsam kill is already on disk.
enum ProbeLog {
    private static let lock = NSLock()
    private static let started = Date()
    private static var handle: FileHandle?

    static func write(_ text: String) {
        lock.lock()
        defer { lock.unlock() }
        if handle == nil {
            let url = AppGroup.logURL
            if !FileManager.default.fileExists(atPath: url.path) {
                FileManager.default.createFile(atPath: url.path, contents: nil)
            }
            handle = try? FileHandle(forWritingTo: url)
            _ = try? handle?.seekToEnd()
        }
        let elapsed = String(format: "%.1f", Date().timeIntervalSince(started))
        guard let data = "[\(elapsed)] \(text)\n".data(using: .utf8) else { return }
        try? handle?.write(contentsOf: data)
        try? handle?.synchronize()
    }
}

final class MemorySampler {
    private let queue = DispatchQueue(label: "probe.sampler")
    private var timer: DispatchSourceTimer?
    private var pressure: DispatchSourceMemoryPressure?
    private var peak: Double = 0
    private let started = Date()

    init(logURL: URL) {
        ProbeLog.write("---- tunnel start \(Date()) log=\(logURL.lastPathComponent)")
    }

    func start(every interval: TimeInterval) {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: interval)
        timer.setEventHandler { [weak self] in self?.sample() }
        timer.resume()
        self.timer = timer

        let pressure = DispatchSource.makeMemoryPressureSource(
            eventMask: [.normal, .warning, .critical], queue: queue
        )
        pressure.setEventHandler { [weak pressure] in
            guard let event = pressure?.data else { return }
            let level: Int32 = event.contains(.critical) ? 3 : event.contains(.warning) ? 2 : 0
            concord_memory_pressure(level)
            ProbeLog.write("pressure level=\(level)")
        }
        pressure.resume()
        self.pressure = pressure
    }

    private func sample() {
        let mib = Double(Self.footprint()) / 1_048_576
        peak = max(peak, mib)
        let t = Int(Date().timeIntervalSince(started))
        ProbeLog.write(String(format: "mem t=%d footprint=%.1f peak=%.1f", t, mib, peak))
    }

    static func footprint() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size
        )
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return status == KERN_SUCCESS ? info.phys_footprint : 0
    }
}
