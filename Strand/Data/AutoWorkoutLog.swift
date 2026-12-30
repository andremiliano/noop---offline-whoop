import Foundation

/// A workout NOOP added by itself, and what became of it.
///
/// The workout itself is an ordinary manual row in the store; this is the note beside it. It is what marks the
/// row as automatic, offers the likely types, and keeps a stretch the wearer removed from being added again.
struct AutoWorkoutEntry: Codable, Equatable, Identifiable {
    var start: Int
    var end: Int
    var sport: String
    /// The next likeliest types, best first, never containing `sport`.
    var alternatives: [String]
    var addedAt: Int
    /// The wearer picked, kept or edited it: NOOP no longer moves its times or gives way to an import.
    var reviewed = false
    /// The wearer said it was not a workout. Kept so the stretch stays removed.
    var removed = false

    var id: Int { start }

    /// Apple Health gets it once the wearer has looked at it, or an hour after it was added: a type changed later
    /// replaces the Health workout, and an app that already imported the first would then show two.
    static let healthHoldSeconds = 3600
    func waitsForHealth(now: Int) -> Bool { !reviewed && !removed && now - addedAt < Self.healthHoldSeconds }

    func overlaps(_ s: Int, _ e: Int) -> Bool { start < e && s < end }
}

/// The automatic workouts of the last month, newest last. In UserDefaults: a handful of small entries that mean
/// nothing without this device's store.
enum AutoWorkoutLog {
    static let key = "autoWorkout.entries.v1"
    private static let keepSeconds = 30 * 86_400

    static func load(_ defaults: UserDefaults = .standard) -> [AutoWorkoutEntry] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([AutoWorkoutEntry].self, from: data)) ?? []
    }

    static func save(_ entries: [AutoWorkoutEntry], now: Int = Int(Date().timeIntervalSince1970),
                     _ defaults: UserDefaults = .standard) {
        let kept = entries.filter { $0.end >= now - keepSeconds }.sorted { $0.start < $1.start }
        if let data = try? JSONEncoder().encode(kept) { defaults.set(data, forKey: key) }
    }

    /// Start times of every workout NOOP added by itself, kept for good. The entries above go after a month
    /// and match only an unedited start, so on their own an automatic workout read "Manual" a month later,
    /// after its time was edited, or on the detail screen. Starts are a few bytes each.
    static let marksKey = "autoWorkout.marks.v1"

    /// The marked starts, folding in any live entry not yet marked (so marks also cover entries written
    /// before they existed).
    static func marks(_ defaults: UserDefaults = .standard) -> Set<Int> {
        let stored = Set(defaults.array(forKey: marksKey) as? [Int] ?? [])
        let live = Set(load(defaults).filter { !$0.removed }.map(\.start))
        let all = stored.union(live)
        if all != stored { defaults.set(all.sorted(), forKey: marksKey) }
        return all
    }

    static func setMarked(_ start: Int, _ on: Bool, _ defaults: UserDefaults = .standard) {
        var all = Set(defaults.array(forKey: marksKey) as? [Int] ?? [])
        if on { all.insert(start) } else { all.remove(start) }
        defaults.set(all.sorted(), forKey: marksKey)
    }

    /// An edit moved a workout's start: the mark (and the entry, if still kept) follow it.
    static func moveMark(from old: Int, to new: Int, _ defaults: UserDefaults = .standard) {
        guard old != new, marks(defaults).contains(old) else { return }
        setMarked(old, false, defaults)
        setMarked(new, true, defaults)
        update(start: old, defaults) { $0.start = new }
    }

    /// Changes the entry that starts at `start`, if there is one.
    static func update(start: Int, _ defaults: UserDefaults = .standard, _ change: (inout AutoWorkoutEntry) -> Void) {
        var all = load(defaults)
        guard let i = all.firstIndex(where: { $0.start == start }) else { return }
        change(&all[i])
        save(all, defaults)
    }
}

/// What to do with the workouts a scan found. Pure, so the rules are tested without a store.
enum AutoWorkoutPlan {
    /// A stretch that ended less than this long ago may still be going, or just have slowed.
    static let settleSeconds = 10 * 60
    /// Growth smaller than this is the same end seen again.
    static let growSeconds = 3 * 60

    struct Changes: Equatable {
        var add: [DetectedSpan] = []
        /// An added workout that carried on after a long break: the entry's start, and its new end.
        var extend: [DetectedSpan] = []
        /// Added workouts another app or strap also recorded: theirs is kept.
        var retire: [Int] = []
    }
    struct DetectedSpan: Equatable { let start: Int; let end: Int; let avgBpm: Int }

    static func isRow(_ row: (start: Int, end: Int, sport: String, manual: Bool), of e: AutoWorkoutEntry) -> Bool {
        row.manual && row.start == e.start && row.sport == e.sport
    }

    static func plan(found: [DetectedSpan], rows: [(start: Int, end: Int, sport: String, manual: Bool)],
                     entries: [AutoWorkoutEntry], now: Int) -> Changes {
        var out = Changes()
        for e in entries where !e.removed && !e.reviewed {
            // Whether or not its own row is in the list: a same-sport import already hides it there, and the
            // hidden row would still be written to Apple Health as a second workout.
            let recorded = rows.contains { r in
                guard !isRow(r, of: e) else { return false }
                let shared = min(r.end, e.end) - max(r.start, e.start)
                return shared > 0 && Double(shared) > 0.5 * Double(max(1, min(r.end - r.start, e.end - e.start)))
            }
            if recorded { out.retire.append(e.start) }
        }
        for f in found where now - f.end >= settleSeconds {
            let known = entries.filter { $0.overlaps(f.start, f.end) }
            guard known.isEmpty else {
                // Already dealt with. It may only grow, and only while it is still NOOP's own and still there.
                if known.count == 1, let e = known.first, !e.removed, !e.reviewed, !out.retire.contains(e.start),
                   f.end - e.end >= growSeconds, rows.contains(where: { isRow($0, of: e) }) {
                    out.extend.append(DetectedSpan(start: e.start, end: f.end, avgBpm: f.avgBpm))
                }
                continue
            }
            if rows.contains(where: { $0.start < f.end && f.start < $0.end }) { continue }
            out.add.append(f)
        }
        return out
    }
}
