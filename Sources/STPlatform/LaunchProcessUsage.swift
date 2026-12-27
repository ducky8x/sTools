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
        // The counts belong to the host. A translated process can use smaller pages.
        var pageSize: vm_size_t = 0
        guard host_page_size(host, &pageSize) == KERN_SUCCESS else { return nil }
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return Memory(total: physicalMemoryBytes, free: UInt64(stats.free_count),
                      inactive: UInt64(stats.inactive_count), pageSize: UInt64(pageSize))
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

    struct TickScale: Sendable {
        let numerator: UInt64
        let denominator: UInt64

        func nanoseconds(_ ticks: UInt64) -> UInt64? {
            let product = ticks.multipliedFullWidth(by: numerator)
            guard numerator > 0, product.high < denominator else { return nil }
            return denominator.dividingFullWidth(product).quotient
        }
    }

    private static let processTimebase: TickScale? = {
        #if arch(x86_64)
        // Under Rosetta, mach_timebase_info describes the translated clock.
        // proc_pid_rusage still returns ticks from the host's hardware clock.
        var translated: Int32 = 0
        var size = MemoryLayout.size(ofValue: translated)
        if sysctlbyname("sysctl.proc_translated", &translated, &size, nil, 0) == 0, translated == 1 {
            var frequency: UInt64 = 0
            size = MemoryLayout.size(ofValue: frequency)
            guard sysctlbyname("hw.tbfrequency", &frequency, &size, nil, 0) == 0, frequency > 0 else { return nil }
            return TickScale(numerator: 1_000_000_000, denominator: frequency)
        }
        #endif
        var scale = mach_timebase_info_data_t()
        guard mach_timebase_info(&scale) == KERN_SUCCESS else { return nil }
        return TickScale(numerator: UInt64(scale.numer), denominator: UInt64(scale.denom))
    }()

    public static func process(pid: Int32) -> Process? {
        guard pid > 0 else { return nil }
        var info = rusage_info_v2()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            proc_pid_rusage(pid, RUSAGE_INFO_V2, UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: rusage_info_t?.self))
        }
        let (ticks, overflow) = info.ri_user_time.addingReportingOverflow(info.ri_system_time)
        guard result == 0, !overflow, let nanoseconds = processTimebase?.nanoseconds(ticks) else { return nil }
        return Process(identity: info.ri_proc_start_abstime, cpuNanoseconds: nanoseconds, physicalBytes: info.ri_phys_footprint)
    }
}
