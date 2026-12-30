import Foundation

/// What a training clock actually did, in wall-clock time: when each section began (after any pause or
/// a phone that slept through it) and when the clock ended. Kept so a finished workout can be split into
/// the timer's own sections with their names. Small and local: the last `keep` runs in UserDefaults.
struct WorkoutTimerRun: Codable, Equatable {
    struct Mark: Codable, Equatable {
        /// Unix seconds the section began.
        let ts: Int
        /// "work", "rest" or "blockRest".
        let kind: String
        let name: String?
        let step: Int
        let block: Int
    }
    let startTs: Int
    var endTs: Int?
    var marks: [Mark]
}

enum WorkoutTimerLog {
    static let key = "workoutTimer.runs"
    static let keep = 40

    static func all(_ defaults: UserDefaults = .standard) -> [WorkoutTimerRun] {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([WorkoutTimerRun].self, from: $0) } ?? []
    }

    /// Insert or replace the run that began at `run.startTs`.
    static func save(_ run: WorkoutTimerRun, _ defaults: UserDefaults = .standard) {
        var runs = all(defaults).filter { $0.startTs != run.startTs }
        runs.append(run)
        runs.sort { $0.startTs < $1.startTs }
        if runs.count > keep { runs.removeFirst(runs.count - keep) }
        if let data = try? JSONEncoder().encode(runs) { defaults.set(data, forKey: key) }
    }

    /// Runs whose sections overlap the window [from, to).
    static func runs(overlapping from: Int, _ to: Int, _ defaults: UserDefaults = .standard) -> [WorkoutTimerRun] {
        all(defaults).filter { run in
            let end = run.endTs ?? (run.marks.last.map { $0.ts + 1 } ?? run.startTs)
            return run.startTs < to && end > from
        }
    }
}
