import Darwin

/// Asks the kernel for a higher jetsam limit, which only a process with the
/// private memorystatus entitlement may do.
enum MemoryLimit {
    private static let setTaskLimit: UInt32 = 6 // MEMORYSTATUS_CMD_SET_JETSAM_TASK_LIMIT
    private static let setProperties: UInt32 = 7 // MEMORYSTATUS_CMD_SET_MEMLIMIT_PROPERTIES
    private static let getProperties: UInt32 = 8 // MEMORYSTATUS_CMD_GET_MEMLIMIT_PROPERTIES

    static func raise(toMiB mib: Int32) -> (requested: Int32, result: Int32, readBack: Int32) {
        let pid = getpid()
        var result = memorystatus_control(setTaskLimit, pid, UInt32(mib), nil, 0)
        if result != 0 || readBack(pid) < mib {
            var wanted = probe_memlimit_properties_t(
                memlimit_active: mib, memlimit_active_attr: 0,
                memlimit_inactive: mib, memlimit_inactive_attr: 0
            )
            let second = memorystatus_control(
                setProperties, pid, 0, &wanted, MemoryLayout<probe_memlimit_properties_t>.size
            )
            ProbeLog.write("limit fallback set-properties result=\(second) errno=\(errno)")
            if second == 0 { result = 0 }
        }
        return (mib, result, readBack(pid))
    }

    static func current() -> Int32 { readBack(getpid()) }

    private static func readBack(_ pid: Int32) -> Int32 {
        var current = probe_memlimit_properties_t()
        let status = memorystatus_control(
            getProperties, pid, 0, &current, MemoryLayout<probe_memlimit_properties_t>.size
        )
        return status == 0 ? current.memlimit_active : -1
    }
}
