import Foundation
import StrandAnalytics
import WhoopStore

/// Automatic workouts: the write side of the opt-in "Auto-detect workouts" setting. A stretch that looks like a
/// workout is saved like any other, named with the best guess, and can be renamed or removed in one tap.
extension Repository {

    /// Looks for workouts since the last sync and saves them. Returns the ones added just now, oldest first, so
    /// the caller can announce them. Runs one at a time: a sync and a refresh can both ask at once, and a sync that
    /// finishes during a scan gets one of its own right after. `complete`: the strap has sent everything it has.
    func recordAutoWorkouts(complete: Bool = true) async -> [AutoWorkoutEntry] {
        guard PuffinExperiment.autoDetectWorkoutsEnabled else { return [] }
        guard !AutoWorkoutRun.busy else {
            if complete { AutoWorkoutRun.again = true }
            return []
        }
        AutoWorkoutRun.busy = true
        defer { AutoWorkoutRun.busy = false }
        var added = await scanForAutoWorkouts(complete: complete)
        while AutoWorkoutRun.again {
            AutoWorkoutRun.again = false
            added += await scanForAutoWorkouts(complete: true)
        }
        return added
    }

    private func scanForAutoWorkouts(complete: Bool) async -> [AutoWorkoutEntry] {
        let saved = await workoutRows()
        let spans = saved.map { (start: $0.startTs, end: $0.endTs, sport: $0.sport, manual: $0.source == "manual") }
        let before = AutoWorkoutLog.load()
        let found = await autoDetectCandidates(saved: saved, complete: complete) { row in
            before.contains { $0.start == row.startTs && !$0.reviewed && row.source == "manual" }
        }
        let now = Int(Date().timeIntervalSince1970)
        // Read again after the waits: the wearer may have answered one meanwhile.
        let changes = AutoWorkoutPlan.plan(
            found: found.map { .init(start: $0.startSec, end: $0.endSec, avgBpm: $0.avgBpm) },
            rows: spans, entries: AutoWorkoutLog.load(), now: now)
        guard changes != .init() else { return [] }

        for start in changes.retire {
            guard let e = AutoWorkoutLog.load().first(where: { $0.start == start }), !e.reviewed,
                  let row = autoRow(start: e.start, end: e.end, sport: e.sport, avgBpm: nil)   // deleted by its key
            else { continue }
            await deleteWorkout(row)
            AutoWorkoutLog.update(start: start) { $0.removed = true }
            autoDetectLog?("Auto workout \(start): another source recorded it, keeping theirs")
        }
        for x in changes.extend {
            guard let e = AutoWorkoutLog.load().first(where: { $0.start == x.start }), !e.reviewed,
                  let row = autoRow(start: x.start, end: x.end, sport: e.sport, avgBpm: x.avgBpm) else { continue }
            await saveManualWorkout(row)
            AutoWorkoutLog.update(start: x.start) { $0.end = x.end }
            autoDetectLog?("Auto workout \(x.start): carried on, now ends \(x.end)")
        }
        var added: [AutoWorkoutEntry] = []
        if !changes.add.isEmpty {
            let history = await workoutTypeHistory(saved, now: now)
            let names = saved.map(\.sport).filter(WorkoutTypeGuess.isNamed)   // newest first, as the rows are
            for a in changes.add {
                let f = await workoutFeatures(start: a.start, end: a.end)
                let types = f.map { WorkoutTypeGuess.ranked($0, start: a.start, history: history, names: names) }
                    ?? [WorkoutTypeGuess.unknown]
                guard let row = autoRow(start: a.start, end: a.end, sport: types[0], avgBpm: a.avgBpm) else { continue }
                await saveManualWorkout(row)
                let e = AutoWorkoutEntry(start: a.start, end: a.end, sport: types[0],
                                         alternatives: Array(types.dropFirst()), addedAt: now)
                AutoWorkoutLog.save(AutoWorkoutLog.load() + [e])
                AutoWorkoutLog.setMarked(a.start, true)
                added.append(e)
                autoDetectLog?("Auto workout added \(a.start)-\(a.end) avg \(a.avgBpm)")
            }
        }
        await refresh()
        noteAutoWorkoutsChanged()
        return added
    }

    /// The newest automatic workout the wearer has not looked at, if its row is still there.
    func pendingAutoWorkout() async -> AutoWorkoutEntry? {
        let open = AutoWorkoutLog.load().filter { !$0.removed && !$0.reviewed }
        guard let oldest = open.first else { return nil }
        let days = max(1, (Int(Date().timeIntervalSince1970) - oldest.start) / 86_400 + 1)
        let rows = await workoutRows(days: days)
        return open.last { e in rows.contains { $0.source == "manual" && $0.startTs == e.start && $0.sport == e.sport } }
    }

    func keepAutoWorkout(start: Int) {
        AutoWorkoutLog.update(start: start) { $0.reviewed = true }
        noteAutoWorkoutsChanged()
        Task { await loadWaitingAutoWorkout() }
    }

    /// The wearer edited or merged the row themselves: their times and notes are final, and no scan moves them.
    func noteAutoWorkoutEdited(start: Int, sport: String) {
        guard AutoWorkoutLog.load().contains(where: { $0.start == start && !$0.removed }) else { return }
        AutoWorkoutLog.update(start: start) {
            $0.reviewed = true
            $0.alternatives.removeAll { $0 == sport }
            $0.sport = sport
        }
        AutoWorkoutNotifier.clear(start: start)
        noteAutoWorkoutsChanged()
    }

    /// Renames an automatic workout. The one it had stays among the choices.
    func setAutoWorkoutType(start: Int, sport: String) async {
        guard let e = AutoWorkoutLog.load().first(where: { $0.start == start }), !e.removed else { return }
        if sport != e.sport, let old = await autoWorkoutRow(e) {
            let row = WorkoutRow(startTs: old.startTs, endTs: old.endTs, sport: sport, source: old.source,
                                 durationS: old.durationS, energyKcal: old.energyKcal, avgHr: old.avgHr,
                                 maxHr: old.maxHr, strain: old.strain, distanceM: old.distanceM,
                                 zonesJSON: old.zonesJSON, notes: old.notes, steps: old.steps)
            await saveManualWorkout(row, replacing: old)
        }
        AutoWorkoutLog.update(start: start) {
            $0.reviewed = true
            guard sport != $0.sport else { return }
            $0.alternatives = [$0.sport] + $0.alternatives.filter { $0 != sport }
            $0.sport = sport
        }
        autoDetectLog?("Auto workout \(start): type set by the wearer")
        await refresh()
        noteAutoWorkoutsChanged()
    }

    /// Not a workout: takes the row away and keeps the stretch from being added again.
    func removeAutoWorkout(start: Int) async {
        guard let e = AutoWorkoutLog.load().first(where: { $0.start == start }), !e.removed else { return }
        if let row = await autoWorkoutRow(e) {
            removedAutoWorkoutRow = row
            await deleteWorkout(row)
        }
        AutoWorkoutLog.update(start: start) { $0.removed = true }
        AutoWorkoutLog.setMarked(start, false)
        autoDetectLog?("Auto workout \(start): removed by the wearer")
        await refresh()
        noteAutoWorkoutsChanged()
    }

    /// Undoes `removeAutoWorkout`.
    func restoreAutoWorkout(_ e: AutoWorkoutEntry) async {
        let whole = removedAutoWorkoutRow.flatMap { $0.startTs == e.start && $0.sport == e.sport ? $0 : nil }
        guard let row = whole ?? autoRow(start: e.start, end: e.end, sport: e.sport, avgBpm: nil) else { return }
        await saveManualWorkout(row)
        AutoWorkoutLog.update(start: e.start) { $0.removed = false }
        AutoWorkoutLog.setMarked(e.start, true)
        await refresh()
        noteAutoWorkoutsChanged()
    }

    /// The saved row behind an entry.
    func autoWorkoutRow(_ e: AutoWorkoutEntry) async -> WorkoutRow? {
        let days = max(1, (Int(Date().timeIntervalSince1970) - e.start) / 86_400 + 1)
        return await workoutRows(days: days).first { $0.source == "manual" && $0.startTs == e.start && $0.sport == e.sport }
    }

    private func autoRow(start: Int, end: Int, sport: String, avgBpm: Int?) -> WorkoutRow? {
        WorkoutSource.buildManualRowFromSpan(start: Date(timeIntervalSince1970: TimeInterval(start)),
                                             end: Date(timeIntervalSince1970: TimeInterval(end)),
                                             sport: sport, avgHr: avgBpm, energyKcal: nil)
    }

    // MARK: - What the type guess learns from

    /// The wearer's named workouts of the last four months, newest 60, with how each moved. Automatic ones count
    /// only once the wearer has looked at them, or the guess would learn from itself.
    private func workoutTypeHistory(_ saved: [WorkoutRow], now: Int) async -> [WorkoutTypeGuess.Past] {
        let unseen = Set(AutoWorkoutLog.load().filter { !$0.reviewed }.map(\.start))
        let rows = saved.filter {
            $0.startTs > now - 120 * 86_400 && $0.endTs - $0.startTs >= 600 && WorkoutTypeGuess.isNamed($0.sport)
                && !($0.source == "manual" && unseen.contains($0.startTs))
        }.prefix(60)
        // Reading an hour of motion per workout is the slow part and never changes, so it is kept.
        let key = "autoWorkout.features.v2"   // v2 adds cadence
        let cached = UserDefaults.standard.data(forKey: key)
            .flatMap { try? JSONDecoder().decode([String: WorkoutTypeGuess.Features].self, from: $0) } ?? [:]
        var kept: [String: WorkoutTypeGuess.Features] = [:]
        var out: [WorkoutTypeGuess.Past] = []
        for r in rows {
            let id = "\(r.startTs):\(r.endTs)"
            let f: WorkoutTypeGuess.Features?
            if let hit = cached[id] { f = hit } else { f = await workoutFeatures(start: r.startTs, end: r.endTs) }
            guard let f else { continue }
            kept[id] = f
            out.append(.init(sport: r.sport, start: r.startTs, features: f))
        }
        if kept != cached, let data = try? JSONEncoder().encode(kept) { UserDefaults.standard.set(data, forKey: key) }
        return out
    }

    func workoutFeatures(start: Int, end: Int) async -> WorkoutTypeGuess.Features? {
        guard let store = await storeHandle() else { return nil }
        let bpms = await hrSamples(from: start, to: end, limit: 40_000).map(\.bpm)
        guard bpms.count >= 300 else { return nil }
        // The strap that was worn: the first of the known ones with motion here.
        var classes: [Int] = [], counters: [Int] = [], dyn: [Double] = []
        for id in rawPhysiologyReadIds(store: store) {
            let steps = (try? await store.stepSamples(deviceId: id, from: start, to: end, limit: 40_000)) ?? []
            classes = steps.compactMap(\.activityClass)
            guard !classes.isEmpty else { continue }
            counters = steps.map(\.counter)
            dyn = ((try? await store.gravitySamples(deviceId: id, from: start, to: end, limit: 40_000)) ?? []).compactMap(\.dynAccel)
            break
        }
        let day = Repository.localDayKey(Date(timeIntervalSince1970: TimeInterval(start)))
        let resting = days.last { $0.day <= day && $0.restingHr != nil }?.restingHr ?? AutoWorkoutDetector.defaultRestingHR
        return WorkoutTypeGuess.features(bpms: bpms, classes: classes, counters: counters, dynAccel: dyn, seconds: end - start, resting: resting)
    }
}

@MainActor private enum AutoWorkoutRun { static var busy = false, again = false }
