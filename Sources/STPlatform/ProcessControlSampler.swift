import Foundation

/// Keep one sampler per visible page. A missing reading clears that process's history.
public actor ProcessControlSampler {
    public struct App: Identifiable, Sendable {
        public let id: Int32
        public let name: String
        public let coreFraction: Double?
        public let bytes: UInt64?
    }

    public struct Snapshot: Sendable {
        public let cpuFraction: Double?
        public let memory: LaunchProcessUsage.Memory?
        public let apps: [App]
    }

    private var previous: [Int32: LaunchProcessUsage.Process] = [:]
    private var lastTime: ContinuousClock.Instant?
    private var lastCPU: LaunchProcessUsage.CPU?

    public init() {}

    public func sample(_ names: [Int32: String]) -> Snapshot {
        let now = ContinuousClock.now
        return update(names, readings: names.keys.reduce(into: [:]) { $0[$1] = LaunchProcessUsage.process(pid: $1) },
                      cpu: LaunchProcessUsage.systemCPU(), memory: LaunchProcessUsage.memory(), now: now)
    }

    func update(_ names: [Int32: String], readings: [Int32: LaunchProcessUsage.Process],
                cpu: LaunchProcessUsage.CPU?, memory: LaunchProcessUsage.Memory?,
                now: ContinuousClock.Instant) -> Snapshot {
        let elapsed = lastTime?.duration(to: now) ?? .zero
        let apps = names.map { pid, name in
            let reading = readings[pid]
            return App(id: pid, name: name, coreFraction: reading?.coreFraction(since: previous[pid], elapsed: elapsed),
                       bytes: reading?.physicalBytes)
        }.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
        defer {
            previous = readings
            lastCPU = cpu
            lastTime = now
        }
        return Snapshot(cpuFraction: cpu?.fraction(since: lastCPU), memory: memory, apps: apps)
    }
}
