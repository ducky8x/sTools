import Darwin
import Foundation

/// Raw counters for Process Control. The caller owns the sampling interval and history.
public enum LaunchProcessUsage {
    public struct CPU: Sendable {
        public let busy: UInt64
        public let idle: UInt64

        public func fraction(since old: CPU?) -> Double? {
            guard let old, busy >= old.busy, idle >= old.idle else { return nil }
            let active = Double(busy - old.busy)
            let total = active + Double(idle - old.idle)
            return total > 0 ? active / total : nil
        }
    }

    public struct Process: Sendable {
        public let identity: UInt64
        public let cpuNanoseconds: UInt64
        public let physicalBytes: UInt64

        /// Compare the same PID across samples. Its start time catches PID reuse.
        public func coreFraction(since old: Process?, elapsed: Duration) -> Double? {
            guard let old, identity == old.identity, cpuNanoseconds >= old.cpuNanoseconds,
                  elapsed > .zero else { return nil }
            return Double(cpuNanoseconds - old.cpuNanoseconds) / (elapsed / .nanoseconds(1))
        }
    }

    public static var physicalMemoryBytes: UInt64 { ProcessInfo.processInfo.physicalMemory }

    /// Estimate available memory from free and inactive pages. Some inactive pages may need to be written out.
    public struct Memory: Sendable {
        public let total: UInt64
        public let available: UInt64
        public var used: UInt64 { total - available }

        init?(total: UInt64, free: UInt64, inactive: UInt64, pageSize: UInt64) {
            guard total > 0, pageSize > 0, free <= total / pageSize,
                  inactive <= total / pageSize - free else { return nil }
            self.total = total
            available = (free + inactive) * pageSize
        }
    }

    public static func memory() -> Memory? {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: stats) / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return Memory(total: physicalMemoryBytes, free: UInt64(stats.free_count),
                      inactive: UInt64(stats.inactive_count), pageSize: UInt64(getpagesize()))
    }

    public static func systemCPU() -> CPU? {
        var ticks = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: ticks) / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &ticks) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let (user, system, idle, nice) = ticks.cpu_ticks
        return CPU(busy: UInt64(user) + UInt64(system) + UInt64(nice), idle: UInt64(idle))
    }

    public static func process(pid: Int32) -> Process? {
        guard pid > 0 else { return nil }
        var info = rusage_info_v2()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            proc_pid_rusage(pid, RUSAGE_INFO_V2, UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: rusage_info_t?.self))
        }
        var scale = mach_timebase_info_data_t()
        guard result == 0, mach_timebase_info(&scale) == KERN_SUCCESS, scale.denom > 0 else { return nil }
        let ticks = info.ri_user_time + info.ri_system_time
        let nanoseconds = UInt64(scale.denom).dividingFullWidth(ticks.multipliedFullWidth(by: UInt64(scale.numer))).quotient
        return Process(identity: info.ri_proc_start_abstime, cpuNanoseconds: nanoseconds, physicalBytes: info.ri_phys_footprint)
    }
}
