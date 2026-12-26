import Foundation
import Testing
@testable import sTools

struct ProcessSessionTests {
    private let a = ProcessSession.Game(pid: 10, launch: Date(timeIntervalSince1970: 100))
    private let b = ProcessSession.Game(pid: 11, launch: Date(timeIntervalSince1970: 200))

    @Test func alreadyOpenAtStartupNeverReplaysActions() {
        var session = ProcessSession()
        #expect(session.observe(nil, running: []) == nil)
        #expect(session.observe([a], running: [a], at: a.launch) == nil)
        #expect(session.observe([], running: []) == nil)
        #expect(session.observe([b], running: [b]) == .start)
    }

    @Test func aGameAlreadyRunningOnAnotherSpaceDoesNotStartAutomationWhenItAppears() {
        var session = ProcessSession()
        #expect(session.observe([], running: [], at: Date(timeIntervalSince1970: 150)) == nil)
        #expect(session.observe([a], running: [a]) == nil)
        #expect(session.observe([], running: []) == nil)
        #expect(session.observe([b], running: [b]) == .start)
        #expect(session.observe([], running: []) == .end)
    }

    @Test func duplicatesHiddenWindowsAndPermissionLossDoNotEndTheSession() {
        var session = ProcessSession()
        #expect(session.observe([], running: [], at: .distantPast) == nil)
        #expect(session.observe([a], running: [a]) == .start)
        #expect(session.observe([a], running: [a]) == nil)
        #expect(session.observe([], running: [a]) == nil)
        #expect(session.observe([b], running: [a, b]) == nil)
        #expect(session.observe([b], running: [b]) == nil)
        #expect(session.observe(nil, running: []) == nil)
        #expect(session.observe([], running: []) == .end)
        #expect(session.observe([], running: []) == nil)
    }

    @Test func aReusedPIDDoesNotKeepTheOldGameAlive() {
        let replacement = ProcessSession.Game(pid: a.pid, launch: b.launch)
        var session = ProcessSession()
        #expect(session.observe([], running: [], at: .distantPast) == nil)
        #expect(session.observe([a], running: [a]) == .start)
        #expect(session.observe([a], running: [replacement]) == .end)
    }
}

@MainActor
struct ProcessControlRuleTests {
    @Test func manualSwitchesCancelRestoration() {
        let harness = Harness()
        let model = harness.model
        #expect(!model.processRules.hasRules)
        model.changeProcessRule(.crosshair, to: .enable)
        model.changeProcessRule(.windowBackdrop, to: .enable)
        model.applySession(.start)
        #expect(model.isOn(.crosshair))
        #expect(model.isOn(.windowBackdrop))
        model.setTool(.crosshair, on: false)
        model.setTool(.crosshair, on: true)
        model.applySession(.end)
        #expect(model.isOn(.crosshair))
        #expect(!model.isOn(.windowBackdrop))
    }

    @Test func deletingARuleLeavesTheToolAlone() {
        let harness = Harness()
        let model = harness.model
        model.changeProcessRule(.crosshair, to: .enable)
        model.applySession(.start)
        model.changeProcessRule(.crosshair, to: .unchanged)
        model.applySession(.end)
        #expect(model.isOn(.crosshair))
        #expect(!model.processRules.hasRules)
    }
}

extension ProcessControlRuleTests {
    @Test func rulesPersistAndNeverSwitchKeyRebinder() async {
        let h = Harness()
        h.model.changeProcessRule(.keyRebinder, to: .enable)
        h.model.changeProcessRule(.timerOverlay, to: .enable)
        await h.store.flush()
        let rules = h.store.load(ProcessControlRules.self)
        #expect(rules[.keyRebinder] == .unchanged)
        #expect(rules[.timerOverlay] == .enable)
        h.model.applySession(.start)
        #expect(h.timer.status == .ready)
        h.model.applySession(.end)
        #expect(h.timer.status == .off)
    }

    @Test func missingAccessibilityLeavesSwitchesAlone() {
        let h = Harness(accessibility: .denied)
        h.model.changeProcessRule(.crosshair, to: .enable)
        h.model.applySession(.start)
        #expect(!h.model.isOn(.crosshair))
        #expect(h.model.priorToolStates.isEmpty)
        #expect(h.model.lastProcessResult?.contains("Accessibility") == true)
    }
}
