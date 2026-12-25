import Foundation
import Testing
@testable import sTools

struct ProcessSessionTests {
    private let a = ProcessSession.Game(pid: 10, launch: Date(timeIntervalSince1970: 100))
    private let b = ProcessSession.Game(pid: 11, launch: Date(timeIntervalSince1970: 200))

    @Test func alreadyOpenAtStartupNeverReplaysActions() {
        var session = ProcessSession()
        #expect(session.observe(nil, running: []) == nil)
        #expect(session.observe([a], running: [a]) == nil)
        #expect(session.observe([], running: []) == nil)
        #expect(session.observe([b], running: [b]) == .start)
    }

    @Test func duplicatesHiddenWindowsAndPermissionLossDoNotEndTheSession() {
        var session = ProcessSession()
        #expect(session.observe([], running: []) == nil)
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
        #expect(session.observe([], running: []) == nil)
        #expect(session.observe([a], running: [a]) == .start)
        #expect(session.observe([a], running: [replacement]) == .end)
    }
}
