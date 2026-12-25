/// A read-only decision for one enrolled window. No config or profile operations on the event path.
struct FocusedLayoutBinding: Sendable {
    enum Availability: Sendable {
        case ready, disabled, authorizationLost, backendUnavailable, configurationChanged
    }

    private let gate: FocusedLayoutGate
    private let outputs: [KarabinerEvent: KarabinerEvent]

    init?(in root: JSONValue, source: String, enrolled: FocusedWindowSession) {
        let layout = FocusedLayout(in: root, source: source)
        guard layout.issues.isEmpty, !layout.pairs.isEmpty,
              let selected = FocusedRulePlan.selectedProfileName(in: root), selected != source,
              let global = FocusedLayout.uniqueProfile(in: root, named: selected),
              let rules = (global["complex_modifications"]?["rules"] ?? .emptyArray).arrayValue else { return nil }
        do {
            try FocusedRulePlan.checkPriority(layout, in: global, otherRules: rules)
        } catch {
            return nil
        }
        gate = FocusedLayoutGate(enrolled: enrolled)
        outputs = Dictionary(uniqueKeysWithValues: layout.pairs.map { ($0.from, $0.to) })
    }

    /// Nil leaves the key alone. Repeats and releases must settle the original down, not consult this binding again.
    func replacement(forNewDown press: FocusedLayoutGate.Press,
                     confirmation: FocusedLayoutGate.Confirmation?, availability: Availability,
                     now: ContinuousClock.Instant) -> KarabinerEvent? {
        guard availability == .ready, gate.accepts(press, confirmation: confirmation, now: now) else { return nil }
        return outputs[press.key]
    }
}
