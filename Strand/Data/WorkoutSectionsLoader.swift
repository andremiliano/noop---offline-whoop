import Foundation
import WhoopStore

/// Loads a workout's sections (`WorkoutSections`) from the device: the training clock's log for its window
/// and step cadence in 30-second bins, from the strap's counter when it covered the workout, else the
/// phone's pedometer. Shared by the workout page and the after-workout prompt so both see the same cut.
@MainActor
enum WorkoutSectionsLoader {
    struct Result {
        var sections: [WorkoutSections.Section]
        /// The names typed into a training clock that ran during the workout, in order, once each.
        var timerNames: [String]
        /// The 30-second step bins the movement was read from (empty when none were read).
        var bins: [WorkoutSections.Bin] = []
    }

    /// `healthSteps`: the step samples Apple Health holds for the workout (a watch's), used when the strap
    /// did not count it; the phone's pedometer only keeps a week.
    static func load(row: WorkoutRow, repo: Repository, stepsFromStrap: Bool, ticksPerStep: Double,
                     healthSteps: [(start: Int, end: Int, count: Double)] = []) async -> Result {
        let runs = WorkoutTimerLog.runs(overlapping: row.startTs, row.endTs)
        var names: [String] = []
        for n in runs.flatMap({ $0.marks.compactMap(\.name) }) where !names.contains(n) { names.append(n) }

        let family = WorkoutFamily.of(row.sport)
        let wantsMovement = WorkoutCatalog.isOnFoot(row.sport) || [.intervals, .strength, .multisport].contains(family)
        var bins: [WorkoutSections.Bin] = []
        if wantsMovement || !runs.isEmpty, row.endTs - row.startTs <= 4 * 3600 {
            let perTick = max(ticksPerStep, 0.5)
            var t = row.startTs
            while t < row.endTs {
                let e = min(t + WorkoutSections.binSec, row.endTs)
                let steps: Double?
                if stepsFromStrap {
                    steps = await repo.strapStepTicks(from: t, to: e).map { Double($0) / perTick }
                } else if !healthSteps.isEmpty {
                    // A watch writes a sample whenever there are steps, so no sample here means none.
                    steps = WorkoutSections.steps(in: healthSteps, from: t, to: e)
                } else {
                    steps = await WorkoutPedometer.steps(fromSec: t, toSec: e).map(Double.init)
                }
                bins.append(.init(start: t, steps: steps))
                t = e
            }
        }
        let sections = WorkoutSections.sections(workoutStart: row.startTs, workoutEnd: row.endTs,
                                                timerRuns: runs, bins: bins)
        return Result(sections: sections, timerNames: names, bins: bins)
    }

    /// Every tagged workout's whole-session tags with its start, for the habit half of the suggestions.
    static func tagHistory() -> [(ts: Int, tags: [TrainTag])] {
        // A workout's own tags and its sections', once each.
        WorkoutTagStore.all().values.compactMap { e in
            var seen = Set<TrainTag>()
            let tags = (e.tags + e.sections.map(\.tag)).filter { seen.insert($0).inserted }
            return tags.isEmpty ? nil : (e.startTs, tags)
        }
    }
}
