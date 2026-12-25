import Foundation

/// A pure config edit for preview. Only fixture stores exercise the write path.
/// The caller must retain the plan that produced a rule. Never infer ownership from a description.
struct FocusedRulePlan: Sendable {
    enum Problem: Error {
        case unsupported, ambiguous, changed, conflict, monitoringUnavailable
    }

    private let id: UUID
    private let destination: String
    private let target: FocusedTarget
    private let source: String
    private let rule: JSONValue
    private let previous: JSONValue?
    private let createdComplex: Bool
    private let createdRules: Bool

    init(in root: JSONValue, target: FocusedTarget, source: String, destination: String, replacing old: Self? = nil) throws {
        if let old, old.destination != destination || old.target != target { throw Problem.changed }
        let id = old?.id ?? UUID()
        guard let rule = FocusedLayout(in: root, source: source).rule(for: target, id: id) else { throw Problem.unsupported }
        self.id = id
        self.destination = destination
        self.target = target
        self.source = source
        self.rule = rule
        previous = old?.rule
        let complex = ConfigAccess.profile(in: root, named: destination)?["complex_modifications"]
        createdComplex = old?.createdComplex ?? (complex == nil)
        createdRules = old?.createdRules ?? (complex?["rules"] == nil)
        _ = try applying(to: root)
    }

    func applying(to root: JSONValue) throws -> JSONValue {
        try edit(root, remove: false)
    }

    /// Disabling removes the exact generated rule, without restoring a whole old profile.
    func removing(from root: JSONValue) throws -> JSONValue {
        try edit(root, remove: true)
    }

    private func edit(_ root: JSONValue, remove: Bool) throws -> JSONValue {
        guard let profile = FocusedLayout.uniqueProfile(in: root, named: destination) else { throw Problem.ambiguous }
        let profiles = ConfigAccess.profiles(in: root)
        for other in profiles where other["name"]?.stringValue != destination {
            guard let rules = (other["complex_modifications"]?["rules"] ?? .emptyArray).arrayValue,
                  !rules.contains(where: { $0["description"] == rule["description"] }) else { throw Problem.ambiguous }
        }
        let complex = profile["complex_modifications"] ?? .emptyObject
        guard var rules = (complex["rules"] ?? .emptyArray).arrayValue,
              rules.allSatisfy(\.hasUniqueFields) else { throw Problem.ambiguous }
        let matches = rules.indices.filter { rules[$0]["description"] == rule["description"] }
        guard matches.count <= 1 else { throw Problem.ambiguous }
        if !remove {
            // Karabiner 17 defaults to monitoring the frontmost app. A setting can rule it out,
            // but cannot tell us whether the observer is actually running or up to date.
            let global = root["global"] ?? .emptyObject
            let monitoring = global["accessibility_monitoring"] ?? .emptyObject
            guard global.hasUniqueFields, monitoring.hasUniqueFields,
                  (monitoring["frontmost_application"] ?? .bool(true)) == .bool(true) else {
                throw Problem.monitoringUnavailable
            }
            guard Self.selectedProfileName(in: root) == destination else { throw Problem.ambiguous }
            let layout = FocusedLayout(in: root, source: source)
            guard layout.rule(for: target, id: id) == rule else { throw Problem.changed }
            let other = rules.indices.filter { $0 != matches.first }.map { rules[$0] }
            try Self.checkPriority(layout, in: profile, otherRules: other)
        }
        if remove {
            guard let index = matches.first else { return root }
            guard rules[index] == rule else { throw Problem.changed }
            rules.remove(at: index)
        } else if let index = matches.first {
            guard rules[index] == rule || rules[index] == previous else { throw Problem.changed }
            rules[index] = rule
        } else {
            guard previous == nil else { throw Problem.changed }
            rules.append(rule)
        }
        // JSONValue accepts a nil literal as JSON null. Remove the field rather than writing null.
        let updated = complex.setting("rules", createdRules && rules.isEmpty ? Optional.none : .array(rules))
        return try ConfigAccess.updateProfile(root, named: destination) {
            $0.setting("complex_modifications", createdComplex && updated == .emptyObject ? Optional.none : updated)
        }
    }

    static func selectedProfileName(in root: JSONValue) -> String? {
        let profiles = ConfigAccess.profiles(in: root)
        guard profiles.allSatisfy({ $0["selected"] == nil || $0["selected"]?.boolValue != nil }),
              profiles.filter({ $0["selected"] == true }).count <= 1 else { return nil }
        return KarabinerConfig(root: root).selectedProfileName
    }

    /// Simple runs before Complex; an incoming mapping can trigger our key even if its source differs.
    /// Only accept disjoint, fully understood pairs. Never move, flatten or try to out-prioritize another rule.
    static func checkPriority(_ layout: FocusedLayout, in profile: JSONValue, otherRules: [JSONValue]) throws {
        let protected = Set(layout.pairs.flatMap { [$0.from, $0.to] })
        func check(_ entry: JSONValue) throws {
            guard let pair = FocusedLayout.Pair(entry), !protected.contains(pair.from), !protected.contains(pair.to) else {
                throw Problem.conflict
            }
        }
        guard let devices = (profile["devices"] ?? .emptyArray).arrayValue else { throw Problem.ambiguous }
        for scope in [profile] + devices {
            guard scope.hasUniqueFields, let entries = (scope["simple_modifications"] ?? .emptyArray).arrayValue,
                  (scope["fn_function_keys"] ?? .emptyArray) == .emptyArray else { throw Problem.ambiguous }
            for entry in entries { try check(entry) }
        }
        for other in otherRules {
            guard other.hasUniqueFields, other["description"]?.stringValue != nil,
                  let entries = other["manipulators"]?.arrayValue, !entries.isEmpty else { throw Problem.ambiguous }
            for entry in entries {
                guard entry.hasUniqueFields, entry["type"] == "basic" else { throw Problem.conflict }
                try check(entry.setting("type", nil))
            }
        }
    }
}
