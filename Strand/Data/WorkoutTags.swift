import Foundation

/// What the wearer trained in a workout: muscle groups for strength, the machine or movement for each part
/// of a mixed session. Tapped by the wearer from suggestions (`WorkoutTagSuggest`) or the full list, and
/// kept on the device beside the workout (`WorkoutTagStore`), like its route.
enum TrainTag: String, CaseIterable, Codable, Hashable {
    // Muscles
    case chest, back, shoulders, biceps, triceps, legs, glutes, core, fullBody
    // Cardio
    case run, walk, bike, row, skiErg, swim, jumpRope
    // Functional / Hyrox stations
    case sledPush, sledPull, burpees, wallBalls, lunges, farmersCarry, boxJumps, kettlebell

    enum Group: CaseIterable { case muscle, cardio, functional }

    var group: Group {
        switch self {
        case .chest, .back, .shoulders, .biceps, .triceps, .legs, .glutes, .core, .fullBody: return .muscle
        case .run, .walk, .bike, .row, .skiErg, .swim, .jumpRope: return .cardio
        default: return .functional
        }
    }

    /// The eight Hyrox stations in race order. A hint only: training sessions mix and reorder them.
    static let hyroxStations: [TrainTag] = [.skiErg, .sledPush, .sledPull, .burpees, .row, .farmersCarry,
                                            .lunges, .wallBalls]
}

/// The tags kept for one workout: the whole session's, and each section's (by section start).
struct WorkoutTagEntry: Codable, Equatable {
    struct SectionTag: Codable, Equatable {
        let start: Int
        let tag: TrainTag
        /// How the wearer moved in that section, so later suggestions can learn "a still, hard section is
        /// usually the bike for me".
        let move: String?
    }
    var startTs: Int
    var tags: [TrainTag] = []
    var sections: [SectionTag] = []
}

enum WorkoutTagStore {
    static let key = "workoutTags.v1"

    static func entryKey(startTs: Int, sport: String) -> String { "\(startTs)|\(sport)" }

    static let autofilledKey = "workoutTags.autofilled"

    /// Tags the sections the wearer named in the training clock ("Bench press" is Chest, "Ski" the
    /// SkiErg), and the workout with each named section's tags, the first time the workout is seen
    /// untagged. Once per workout: tags cleared afterwards stay cleared. Returns the entry, saved.
    static func autofill(_ entry: WorkoutTagEntry, sections: [WorkoutSections.Section], sport: String,
                         _ defaults: UserDefaults = .standard) -> WorkoutTagEntry {
        let k = entryKey(startTs: entry.startTs, sport: sport)
        var done = Set(defaults.stringArray(forKey: autofilledKey) ?? [])
        guard entry.tags.isEmpty, entry.sections.isEmpty, !done.contains(k) else { return entry }
        var e = entry
        for s in sections {
            guard case .named(let n) = s.label, let t = WorkoutTagSuggest.tags(forName: n).first else { continue }
            e.sections.append(.init(start: s.start, tag: t, move: s.move.map { "\($0)" }))
            for x in WorkoutTagSuggest.tags(forName: n) where !e.tags.contains(x) { e.tags.append(x) }
        }
        guard !e.sections.isEmpty else { return entry }
        done.insert(k)
        defaults.set(Array(done), forKey: autofilledKey)
        save(e, sport: sport, defaults)
        return e
    }

    /// The tags (whole workout and sections, once each) of every other tagged workout of `sport`.
    static func sameSport(_ sport: String, except startTs: Int, _ defaults: UserDefaults = .standard) -> [[TrainTag]] {
        all(defaults).compactMap { key, e in
            guard e.startTs != startTs, key.split(separator: "|", maxSplits: 1).last.map(String.init) == sport else { return nil }
            var seen = Set<TrainTag>()
            let tags = (e.tags + e.sections.map(\.tag)).filter { seen.insert($0).inserted }
            return tags.isEmpty ? nil : tags
        }
    }

    static func all(_ defaults: UserDefaults = .standard) -> [String: WorkoutTagEntry] {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([String: WorkoutTagEntry].self, from: $0) } ?? [:]
    }

    static func load(startTs: Int, sport: String, _ defaults: UserDefaults = .standard) -> WorkoutTagEntry {
        all(defaults)[entryKey(startTs: startTs, sport: sport)] ?? WorkoutTagEntry(startTs: startTs)
    }

    static func save(_ entry: WorkoutTagEntry, sport: String, _ defaults: UserDefaults = .standard) {
        var everything = all(defaults)
        let k = entryKey(startTs: entry.startTs, sport: sport)
        if entry.tags.isEmpty && entry.sections.isEmpty { everything[k] = nil } else { everything[k] = entry }
        if let data = try? JSONEncoder().encode(everything) { defaults.set(data, forKey: key) }
    }
}

/// Ranked suggestions for what a workout (or one section of it) was, from what this workout shows and
/// from the wearer's own past tags. Every source is evidence the wearer can see: the names typed into the
/// training clock, how they moved in each section, and what they usually tag. Nothing here claims more:
/// heart rate and steps cannot tell chest from legs, so muscles come from names and habit only.
enum WorkoutTagSuggest {

    // MARK: - Names (training clock, scanned workouts)

    /// Tags a typed exercise name points to, in English and Portuguese. Empty when nothing matches.
    static func tags(forName raw: String) -> [TrainTag] {
        let n = raw.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        func has(_ words: String...) -> Bool { words.contains { n.contains($0) } }
        var out: [TrainTag] = []
        func add(_ t: TrainTag...) { for x in t where !out.contains(x) { out.append(x) } }

        if has("ski") { add(.skiErg) }
        if has("sled push", "push sled", "empurrar treno") { add(.sledPush) }
        if has("sled pull", "pull sled", "puxar treno") { add(.sledPull) }
        if has("wall ball", "wallball") { add(.wallBalls) }
        if has("burpee") { add(.burpees) }
        if has("farmer") { add(.farmersCarry) }
        if has("box jump") { add(.boxJumps) }
        if has("kettlebell", "kb ", "swing") { add(.kettlebell) }
        if has("jump rope", "skipping", "double under", "corda") { add(.jumpRope) }
        if has("swim", "natacao") { add(.swim) }
        if has("bike", "cycle", "assault", "echo", "bicicleta", "spin") { add(.bike) }
        if has("run", "corrida", "correr", "treadmill") { add(.run) }
        let liftedRow = has("barbell row", "dumbbell row", "bent over", "seated row", "cable row", "db row",
                            "remada")
        if liftedRow { add(.back, .biceps) }
        else if has("row", "remo") && !has("ski") { add(.row) }
        if has("lunge", "afundo", "avanco") { add(.lunges, .legs, .glutes) }
        if has("bench", "supino", "push-up", "push up", "pushup", "press-up", "flexo", "fly", "peito", "chest") {
            add(.chest)
            if has("bench", "supino", "push", "press-up", "flexo") { add(.triceps) }
        }
        if has("dip") { add(.triceps, .chest) }
        if has("squat", "agachamento", "leg press", "leg ext", "leg curl", "calf", "step-up", "step up", "perna", "legs") {
            add(.legs, .glutes)
        }
        if has("deadlift", "levantamento terra", "rdl") { add(.back, .legs, .glutes) }
        if has("hip thrust", "glute", "gluteo") { add(.glutes) }
        if has("pull-up", "pull up", "pullup", "chin", "lat ", "pulldown", "puxada", "costas") { add(.back, .biceps) }
        if has("curl") && !has("leg curl") { add(.biceps) }
        if has("bicep") { add(.biceps) }
        if has("tricep", "skull", "pushdown", "extensao") { add(.triceps) }
        if has("ohp", "overhead", "shoulder", "lateral raise", "military", "ombro", "desenvolvimento") { add(.shoulders) }
        if has("thruster") { add(.legs, .shoulders) }
        if has("plank", "crunch", "sit-up", "sit up", "situp", "abs", "core", "hollow", "prancha", "abdominal") { add(.core) }
        return out
    }

    // MARK: - A section

    /// Suggestions for one section, best first. `taggedInWorkout` are the section tags already chosen in
    /// this workout: a Hyrox station done once moves to the back, and the station after the last one
    /// tagged gets a nudge, but any order stays possible.
    /// `intensity`: the section's average heart rate as a share of the wearer's maximum, when known. A
    /// section done on the spot with the heart rate near the top reads as a machine (bike, rower, ski).
    static func forSection(move: WorkoutSections.Move?, name: String?, isHyrox: Bool, isRest: Bool,
                           taggedInWorkout: [TrainTag], history: [WorkoutTagEntry],
                           intensity: Double? = nil) -> [TrainTag] {
        if isRest { return [] }
        var score: [TrainTag: Double] = [:]
        func bump(_ t: TrainTag, _ by: Double) { score[t, default: 0] += by }

        if move == .still, let i = intensity {
            if i >= 0.8 { bump(.bike, 2); bump(.row, 1.5); bump(.skiErg, 1.5); bump(.burpees, 1) }
            else if i < 0.65 { bump(.kettlebell, 0.5); bump(.wallBalls, 0.5) }
        }

        if let name { for t in tags(forName: name) { bump(t, 10) } }

        let base: [TrainTag]
        switch move {
        case .run?: base = [.run]
        case .walk?: base = isHyrox ? [.lunges, .farmersCarry, .sledPush, .sledPull, .walk]
                                    : [.walk, .lunges, .farmersCarry, .jumpRope]
        case .still?: base = isHyrox ? [.skiErg, .row, .wallBalls, .burpees, .sledPush, .sledPull]
                                     : [.bike, .row, .skiErg, .burpees, .kettlebell, .wallBalls]
        case nil: base = isHyrox ? TrainTag.hyroxStations + [.run] : [.run, .bike, .row, .burpees]
        }
        for (i, t) in base.enumerated() { bump(t, 3 - Double(i) * 0.3) }

        // The wearer's own habit for sections that moved this way.
        let moveKey = move.map { "\($0)" }
        for entry in history {
            for s in entry.sections where s.move == moveKey { bump(s.tag, 1.5) }
        }

        if isHyrox {
            if let last = taggedInWorkout.last(where: { TrainTag.hyroxStations.contains($0) }),
               let i = TrainTag.hyroxStations.firstIndex(of: last), i + 1 < TrainTag.hyroxStations.count {
                bump(TrainTag.hyroxStations[i + 1], 2)
            }
            for t in taggedInWorkout where TrainTag.hyroxStations.contains(t) { score[t, default: 0] -= 6 }
        }
        return ranked(score, limit: 5)
    }

    // MARK: - The whole workout

    /// Suggestions for the whole workout, best first: what its sections were tagged or named, what the
    /// clock's names point to, and for strength, the muscles the wearer has gone longest without
    /// relative to their own habit, with the ones they usually pair. Empty when there is no evidence.
    /// `sameSport`: the tags of the wearer's earlier workouts of this sport ("my HIIT is bike and
    /// burpees"), each counted by how often it came up.
    static func forWorkout(family: WorkoutFamily, timerNames: [String], sectionTags: [TrainTag],
                           sectionMoves: [WorkoutSections.Move], history: [(ts: Int, tags: [TrainTag])],
                           now: Int, sameSport: [[TrainTag]] = []) -> [TrainTag] {
        var score: [TrainTag: Double] = [:]
        func bump(_ t: TrainTag, _ by: Double) { score[t, default: 0] += by }

        for t in sectionTags { bump(t, 8) }
        for name in timerNames { for t in tags(forName: name) { bump(t, 6) } }
        if sectionMoves.contains(.run) { bump(.run, 4) }
        // The sport itself says it for the single-movement ones.
        switch family {
        case .run: bump(.run, 5)
        case .walk: bump(.walk, 5)
        case .ride: bump(.bike, 5)
        case .swim: bump(.swim, 5)
        case .row: bump(.row, 5)
        default: break
        }
        if !sameSport.isEmpty {
            var seen: [TrainTag: Int] = [:]
            for tags in sameSport { for t in Set(tags) { seen[t, default: 0] += 1 } }
            for (t, n) in seen { bump(t, 4 * Double(n) / Double(sameSport.count)) }
        }

        if family == .strength {
            let past = history.filter { $0.ts < now }.sorted { $0.ts < $1.ts }
            let muscles = TrainTag.allCases.filter { $0.group == .muscle }
            for m in muscles {
                let days = past.filter { $0.tags.contains(m) }.map { $0.ts }
                guard let last = days.last else { continue }
                let since = Double(now - last) / 86_400
                // The wearer's usual gap for this muscle, else a week.
                let gaps = zip(days.dropFirst(), days).map { Double($0 - $1) / 86_400 }
                let usual = gaps.isEmpty ? 7 : max(1, gaps.reduce(0, +) / Double(gaps.count))
                bump(m, min(4, 2 * since / usual))
            }
            // Pairings: muscles the wearer usually trains together with the current leader.
            if let lead = ranked(score, limit: 1).first, lead.group == .muscle {
                for h in past where h.tags.contains(lead) {
                    for t in h.tags where t != lead && t.group == .muscle { bump(t, 0.75) }
                }
            }
        }
        return ranked(score, limit: 6)
    }

    private static func ranked(_ score: [TrainTag: Double], limit: Int) -> [TrainTag] {
        let order = Dictionary(uniqueKeysWithValues: TrainTag.allCases.enumerated().map { ($1, $0) })
        return score.filter { $0.value > 0 }
            .sorted { $0.value != $1.value ? $0.value > $1.value : order[$0.key]! < order[$1.key]! }
            .prefix(limit).map(\.key)
    }
}

/// What the wearer trained lately, from their own tags: each tag in the window with how many workouts had
/// it and how long ago the last was, and the muscles they have trained before but not in the window.
enum TrainingBalance {
    struct Row: Equatable {
        let tag: TrainTag
        let times: Int
        let daysAgo: Int
    }

    struct Summary: Equatable {
        let days: Int
        let trained: [Row]
        /// Muscles tagged before the window and not in it, longest ago first.
        let missing: [TrainTag]
    }

    /// Nil when nothing was tagged in the window and nothing is missing (no tags at all).
    static func summary(history: [(ts: Int, tags: [TrainTag])], now: Int, days: Int = 14) -> Summary? {
        let from = now - days * 86_400
        let past = history.filter { $0.ts <= now }
        var times: [TrainTag: Int] = [:]
        var last: [TrainTag: Int] = [:]
        for h in past {
            for t in Set(h.tags) {
                last[t] = max(last[t] ?? .min, h.ts)
                if h.ts >= from { times[t, default: 0] += 1 }
            }
        }
        let order = Dictionary(uniqueKeysWithValues: TrainTag.allCases.enumerated().map { ($1, $0) })
        let trained = times.map { Row(tag: $0.key, times: $0.value, daysAgo: (now - last[$0.key]!) / 86_400) }
            .sorted { $0.times != $1.times ? $0.times > $1.times : order[$0.tag]! < order[$1.tag]! }
        let missing = last.filter { $0.key.group == .muscle && $0.key != .fullBody && times[$0.key] == nil }
            .sorted { $0.value != $1.value ? $0.value < $1.value : order[$0.key]! < order[$1.key]! }
            .map(\.key)
        guard !trained.isEmpty || !missing.isEmpty else { return nil }
        return Summary(days: days, trained: trained, missing: missing)
    }

    /// One line for the coach's context, in the same plain style as the workout lines.
    static func coachLine(_ s: Summary) -> String {
        var line = "Trained in the last \(s.days) days (wearer's tags): "
            + (s.trained.isEmpty ? "nothing tagged"
               : s.trained.map { "\($0.tag.rawValue) \($0.times)x, last \($0.daysAgo)d ago" }.joined(separator: "; "))
        if !s.missing.isEmpty {
            line += ". Not trained in that window: " + s.missing.map(\.rawValue).joined(separator: ", ")
        }
        return line
    }
}
