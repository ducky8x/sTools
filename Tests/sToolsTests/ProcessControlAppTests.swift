import Foundation
import Testing
@testable import sTools

@MainActor
private final class FakeApps: SessionWorkspace {
    var running: [String: SessionAppInstance] = [:]
    var requested: [String] = []
    var refuse = false
    var fail = false
    func isRunning(_ bundle: String) -> Bool { running[bundle] != nil }
    func launch(_ bundle: String) async throws -> SessionAppInstance {
        if fail { throw CancellationError() }
        let instance = SessionAppInstance(bundle: bundle, pid: 99, launch: Date())
        running[bundle] = instance
        return instance
    }
    func quit(_ instance: SessionAppInstance) -> Bool {
        guard running[instance.bundle] == instance else { return false }
        requested.append(instance.bundle)
        return !refuse
    }
}

@MainActor
struct ProcessControlAppTests {
    @Test func onlyOwnedAppsReceiveOneRequestEvenOnRefusal() async {
        let apps = FakeApps()
        let session = SessionApps()
        let rules = [SessionAppRule(id: "open", name: "Existing", closeOnExit: true, openOnStart: true),
                     SessionAppRule(id: "new", name: "New", closeOnExit: true, openOnStart: true),
                     SessionAppRule(id: "keep", name: "Keep", openOnStart: true)]
        _ = try? await apps.launch("open")
        var reports = [String]()
        session.start(rules, in: apps) { reports.append($0) }
        #expect(await waitUntil { reports.count == 3 })
        apps.refuse = true
        #expect(session.end(rules, in: apps).count == 1)
        #expect(session.end(rules, in: apps).isEmpty)
        #expect(apps.requested == ["new"])
    }

    @Test func aRelaunchedAppIsLeftAlone() async {
        let apps = FakeApps()
        let session = SessionApps()
        let rules = [SessionAppRule(id: "demo", name: "Demo", closeOnExit: true, openOnStart: true)]
        session.start(rules, in: apps) { _ in }
        #expect(await waitUntil { apps.isRunning("demo") })
        apps.running["demo"] = SessionAppInstance(bundle: "demo", pid: 99, launch: .distantFuture)
        _ = session.end(rules, in: apps)
        #expect(apps.requested.isEmpty)
    }
}

extension ProcessControlAppTests {
    @Test func launchFailureAndRemovingARuleLeaveNothingToQuit() async {
        let apps = FakeApps()
        apps.fail = true
        let owner = SessionApps()
        let rules = [SessionAppRule(id: "demo", name: "Demo", closeOnExit: true, openOnStart: true)]
        var result = ""
        owner.start(rules, in: apps) { result = $0 }
        #expect(await waitUntil { result.contains("Couldn’t") })
        #expect(owner.end(rules, in: apps).isEmpty)
        apps.fail = false
        owner.start(rules, in: apps) { _ in }
        #expect(await waitUntil { apps.isRunning("demo") })
        owner.forget("demo")
        #expect(owner.end(rules, in: apps).isEmpty)
        #expect(apps.requested.isEmpty)
    }

    @Test func warningsNeedThreeConsecutiveReadingsFromTheSameProcess() {
        var history = ProcessWarnings()
        let a = SessionAppInstance(bundle: "editor", pid: 9, launch: .distantPast)
        let b = SessionAppInstance(bundle: "editor", pid: 9, launch: .distantFuture)
        #expect(history.update([a]).isEmpty)
        #expect(history.update([a]).isEmpty)
        #expect(history.update([b]).isEmpty)
        #expect(history.update([b]).isEmpty)
        #expect(history.update([b]) == [b])
        #expect(history.update([]).isEmpty)
        #expect(history.update([b]).isEmpty)
        let rule = SessionAppRule(id: "editor", name: "Editor", cpuLimit: 75, memoryLimit: 2)
        #expect(!rule.exceeds(cpu: nil, bytes: nil))
        #expect(rule.exceeds(cpu: 0.75, bytes: 0))
        #expect(rule.exceeds(cpu: 0, bytes: 2_147_483_648))
    }

    @Test func protectedTargetsAreExcluded() {
        for id in ["com.ducky8x.sTools", "com.apple.finder", "net.minecraft.client", "com.apple.dock", "org.openjdk.java"] {
            #expect(!MacSessionWorkspace.allowed(id))
        }
    }
}

extension ProcessControlAppTests {
    @Test func alertsAloneNeverLaunchAndRulesStayLocal() async throws {
        let h = Harness()
        let apps = FakeApps()
        h.model.sessionWorkspace = apps
        let rule = SessionAppRule(id: "example", name: "Example", cpuLimit: 100)
        h.model.editSessionApps([rule])
        #expect(!h.model.processRules.hasRules)
        h.model.applySession(.start)
        let file = h.directory.appending(path: "local.stools-settings")
        let summary = try await h.model.exportSettings(to: file)
        #expect(!summary.documentNames.contains(ProcessControlRules.name))
        #expect(apps.running.isEmpty)
        h.model.resetAllToolsToDefault()
        #expect(h.model.processRules == .defaultValue)
        #expect(apps.requested.isEmpty)
    }
}
