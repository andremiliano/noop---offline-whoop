import Foundation

/// Guesses what a detected workout was, from how it moved and how hard it was, against the wearer's own past
/// workouts: what they called the sessions most like this one.
///
/// Checked by guessing each logged workout only from the ones before it: right first time about four times in
/// five. Runs and lifting are nearly always right; sessions that feel alike (HIIT, Hyrox) are told apart mostly by which one the wearer has been doing lately. It only ever
/// names a workout; no score reads it.
enum WorkoutTypeGuess {
    static let unknown = "Workout"

    struct Features: Codable, Equatable {
        /// Shares of the strap's own still / walking / running readings.
        var still: Double, walk: Double, run: Double
        /// How much of the workout has such a reading. A WHOOP 4.0 has none.
        var coverage: Double
        /// Average motion with gravity removed, in g.
        var motion: Double
        /// Average heart rate above resting.
        var above: Double
        /// Strap steps per minute over the whole workout. It tells lifting (few steps) from HIIT
        /// (many more) better than the movement shares do. Zero when the strap counted none.
        var cadence: Double = 0

        var knowsMovement: Bool { coverage >= 0.5 }
    }

    struct Past { let sport: String; let start: Int; let features: Features }

    private static let neighbours = 7, minHistory = 8
    private static let halfLifeDays = 30.0
    /// Nothing the wearer has done looks like this one.
    private static let tooFar = 3.0
    static let runningShare = 0.35

    /// The likeliest types, best first, at most four. `names` are the wearer's recent sports, newest first: they
    /// fill the choices up, so a wrong guess is still one tap from right.
    static func ranked(_ f: Features, start: Int, history: [Past], names: [String]) -> [String] {
        var out: [String] = []
        func add(_ sport: String) { if !out.contains(where: { family($0) == family(sport) }) { out.append(sport) } }
        /// The name the wearer last used for this kind of workout.
        func own(_ fam: String, _ fallback: String) -> String { names.first { family($0) == fam } ?? fallback }

        if f.knowsMovement {
            if f.run >= runningShare { add(own("run", "Running")) }
            let past = history.filter { $0.features.knowsMovement && $0.start < start }
            if past.count >= minHistory {
                let near = past.map { (d: distance(f, $0.features), p: $0) }.sorted { $0.d < $1.d }.prefix(neighbours)
                if out.isEmpty, let first = near.first, first.d > tooFar { add(unknown) }
                var votes: [String: Double] = [:]
                for n in near {
                    let age = Double(start - n.p.start) / 86_400
                    votes[family(n.p.sport), default: 0] += pow(0.5, age / halfLifeDays) / (n.d + 0.5)
                }
                for v in votes.sorted(by: { ($0.value, $1.key) > ($1.value, $0.key) }) { add(own(v.key, v.key)) }
            } else if out.isEmpty {
                if f.walk >= 0.8, f.motion < 0.35 { add(own("walk", "Walking")) }
                else if f.still >= 0.6, f.motion < 0.4 { add(own("strength", "Strength")) }
                else { add(unknown) }
            }
        } else {
            add(unknown)
        }
        for n in names + ["Strength", "HIIT", "Running", "Cycling"] where out.count < 4 { add(n) }
        return Array(out.prefix(4))
    }

    static func distance(_ a: Features, _ b: Features) -> Double {
        let d = [(a.run - b.run) / 0.2, (a.walk - b.walk) / 0.12, (a.still - b.still) / 0.12,
                 (a.motion - b.motion) / 0.25, (a.above - b.above) / 12,
                 (a.cadence - b.cadence) / 15]
        return d.reduce(0) { $0 + $1 * $1 }.squareRoot()
    }

    /// Names for one kind of workout vote together: an import's "Strength Training" is the wearer's "Weightlifting".
    static func family(_ sport: String) -> String {
        let s = sport.lowercased()
        if s.contains("strength") || s.contains("lifting") { return "strength" }
        if s == "running" || s.contains("treadmill run") { return "run" }
        if s == "walking" || s.contains("treadmill walk") { return "walk" }
        return sport
    }

    /// Labels that say nothing about the type teach nothing.
    static func isNamed(_ sport: String) -> Bool {
        !["workout", "activity", "detected", "other", ""].contains(sport.lowercased())
    }

    static func features(bpms: [Int], classes: [Int], counters: [Int] = [], dynAccel: [Double], seconds: Int,
                         resting: Int) -> Features? {
        guard bpms.count >= 300, seconds > 0 else { return nil }
        let n = Double(max(1, classes.count))
        func share(_ c: Int) -> Double { Double(classes.filter { $0 == c }.count) / n }
        return Features(still: share(0), walk: share(1), run: share(2),
                        coverage: dynAccel.isEmpty ? 0 : min(1, Double(classes.count) / Double(seconds)),
                        motion: dynAccel.isEmpty ? 0 : dynAccel.reduce(0, +) / Double(dynAccel.count),
                        above: Double(bpms.reduce(0, +)) / Double(bpms.count) - Double(resting),
                        cadence: Double(steps(counters)) / (Double(seconds) / 60))
    }

    /// Steps the counter rose by, in order. A drop is the counter restarting, not steps.
    static func steps(_ counters: [Int]) -> Int {
        zip(counters, counters.dropFirst()).reduce(0) { $1.1 >= $1.0 ? $0 + $1.1 - $1.0 : $0 }
    }
}
