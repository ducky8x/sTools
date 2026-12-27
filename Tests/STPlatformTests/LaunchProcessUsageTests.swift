import Darwin
import Foundation
import Testing
@testable import STPlatform

struct LaunchProcessUsageTests {
    @Test func readsSystemAndCurrentProcessCounters() throws {
        let system = try #require(LaunchProcessUsage.systemCPU())
        let process = try #require(LaunchProcessUsage.process(pid: ProcessInfo.processInfo.processIdentifier))
        #expect(system.busy > 0)
        #expect(system.idle > 0)
        #expect(process.physicalBytes > 0)
        #expect(LaunchProcessUsage.physicalMemoryBytes > 0)
        #expect(LaunchProcessUsage.process(pid: -1) == nil)
    }

    @Test func processTimeMatchesTheSystemCPUClock() throws {
        let before = Double(clock()) / Double(CLOCKS_PER_SEC)
        let sample = try #require(LaunchProcessUsage.process(pid: getpid()))
        let after = Double(clock()) / Double(CLOCKS_PER_SEC)
        let seconds = Double(sample.cpuNanoseconds) / 1_000_000_000
        #expect(seconds >= before - 0.002 && seconds <= after + 0.002)
    }

    @Test func hardwareTicksConvertWithoutWrapping() {
        let scale = LaunchProcessUsage.TickScale(numerator: 1_000_000_000, denominator: 24_000_000)
        #expect(scale.nanoseconds(24_000_000) == 1_000_000_000)
        #expect(scale.nanoseconds(24_000_000 * 86_400) == 86_400_000_000_000)
        #expect(scale.nanoseconds(.max) == nil)
        #expect(LaunchProcessUsage.TickScale(numerator: 1, denominator: 0).nanoseconds(1) == nil)
    }

    @Test func memoryCountsFreeAndInactivePagesOnce() throws {
        let sample = try #require(LaunchProcessUsage.memory())
        #expect(sample.used + sample.available == LaunchProcessUsage.physicalMemoryBytes)
        let fixed = try #require(LaunchProcessUsage.Memory(total: 40960, free: 1, inactive: 2, pageSize: 4096))
        #expect(fixed.available == 12288)
        #expect(fixed.used == 28672)
        let host = try #require(LaunchProcessUsage.Memory(total: 65536, free: 1, inactive: 2, pageSize: 16384))
        #expect(host.available == 49152)
        #expect(LaunchProcessUsage.Memory(total: 4096, free: 1, inactive: 1, pageSize: 4096) == nil)
    }

    @Test func calculatesCPUFromComparableSamples() {
        let older = LaunchProcessUsage.CPU(busy: 10, idle: 20)
        let newer = LaunchProcessUsage.CPU(busy: 20, idle: 50)
        #expect(newer.fraction(since: older) == 0.25)
        #expect(older.fraction(since: newer) == nil)
        #expect(newer.fraction(since: newer) == nil)
        #expect(newer.fraction(since: nil) == nil)
    }

    @Test func processCPUUsesOneLogicalCoreAsItsUnit() {
        let older = LaunchProcessUsage.Process(identity: 11, cpuNanoseconds: 1_000_000_000, physicalBytes: 100)
        let newer = LaunchProcessUsage.Process(identity: 11, cpuNanoseconds: 2_500_000_000, physicalBytes: 200)
        let other = LaunchProcessUsage.Process(identity: 12, cpuNanoseconds: 3_000_000_000, physicalBytes: 300)
        #expect(newer.coreFraction(since: older, elapsed: .seconds(1)) == 1.5)
        #expect(other.coreFraction(since: older, elapsed: .seconds(1)) == nil)
        #expect(older.coreFraction(since: newer, elapsed: .seconds(1)) == nil)
        #expect(newer.coreFraction(since: older, elapsed: .zero) == nil)
    }
}

struct ProcessControlSamplerTests {
    @Test func losingAnAppDropsItsHistory() async throws {
        let sampler = ProcessControlSampler()
        let start = ContinuousClock.now
        func read(_ second: Int, _ identity: UInt64?) async -> ProcessControlSampler.Snapshot {
            let readings = identity.map { [Int32(42): LaunchProcessUsage.Process(
                identity: $0, cpuNanoseconds: UInt64(second) * 500_000_000, physicalBytes: 100)] } ?? [:]
            return await sampler.update(identity == nil ? [:] : [42: "Example"], readings: readings,
                                        cpu: nil, memory: nil, now: start.advanced(by: .seconds(second)))
        }
        #expect(await read(0, 1).apps.first?.coreFraction == nil)
        #expect(await read(1, 1).apps.first?.coreFraction == 0.5)
        #expect(await read(2, 2).apps.first?.coreFraction == nil)
        #expect(await read(3, nil).apps.isEmpty)
        #expect(await read(4, 2).apps.first?.coreFraction == nil)
    }
}
