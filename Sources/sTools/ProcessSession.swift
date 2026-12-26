import Foundation

/// A session spans all overlapping Minecraft instances, including games on hidden Spaces.
struct ProcessSession {
    struct Game: Hashable {
        let pid: Int32
        let launch: Date
    }

    enum Event { case start, end }

    private(set) var games: Set<Game> = []
    private var hasBaseline = false
    private var startedHere = false

    /// Pass nil when Accessibility or process information is unavailable. Only a confirmed
    /// exit can retire a previously observed game. Ignore stale windows after PID reuse.
    mutating func observe(_ visible: Set<Game>?, running: Set<Game>) -> Event? {
        guard let visible else { return nil }
        let wasEmpty = games.isEmpty
        games = games.union(visible).intersection(running)
        guard hasBaseline else {
            hasBaseline = true
            return nil
        }
        if wasEmpty && !games.isEmpty {
            startedHere = true
            return .start
        }
        if games.isEmpty && startedHere {
            startedHere = false
            return .end
        }
        return nil
    }
}
