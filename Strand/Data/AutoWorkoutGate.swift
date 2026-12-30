import Foundation
import StrandAnalytics

/// Turns a stretch the shared detector flags into the workouts NOOP adds from it.
///
/// The detector flags 12 minutes at or above resting + 30 bpm. That finds nearly every workout, but the heart
/// rate stays above that bar through the walk there and long after the last set, so the stretch starts early
/// and ends late, and its average is diluted. Each stretch is therefore cut down to its hard part before it is
/// judged, and only the hard part is used, so the times are the workout's own.
///
/// What counts as a workout is then a trade between length, effort and how much the heart rate swings: an hour
/// of lifting averages less than a brisk quarter of an hour on the stairs, but lasts, and saw-tooths. The
/// weights are a logistic fit over logged workouts, checked on held-out stretches, and find about nine in ten.
/// A second workout the same day has to clear a higher bar (`isAfterglow`), which removes the false ones that
/// follow a real session. The sample was small, so anything clearly hard also passes without the fit. Applied
/// here, in the app, to the
/// detector's result: the detector itself is shared with Android and left as it is.
enum AutoWorkoutGate {
    /// Clearly hard, on average and at the peak: a workout however short. Stairs and walks do not reach it.
    static let hardAboveResting = 80
    /// The fit: log(minutes), average above resting, and swing (see `swing`). Above zero is a workout.
    private static let fit = (minutes: 3.7146, above: 0.0828, swing: 0.3175, bias: -21.661)

    /// How long an earlier workout keeps the heart rate up enough to pass for another one.
    static let afterglowSeconds = 8 * 3600
    /// What a second workout inside that time has to score. In the fitted sample the
    /// false ones all scored below this, and the real second workouts were runs.
    static let secondWorkoutScore = 2.0

    /// The rest of an earlier workout rather than a new one: it follows one within hours, does not move like a run,
    /// and is not clearly harder than an ordinary busy afternoon with the heart rate still raised.
    static func isAfterglow(_ w: DetectedWorkout, hr: [(ts: Int, bpm: Int)], restingBpm: Int?,
                            earlierEnds: [Int], running: Bool) -> Bool {
        guard !running, earlierEnds.contains(where: { $0 <= w.startSec + 600 && $0 > w.startSec - afterglowSeconds })
        else { return false }
        let above = Double(w.avgBpm - (restingBpm ?? AutoWorkoutDetector.defaultRestingHR))
        let minutes = Double(w.endSec - w.startSec) / 60
        // A steady hard ride swings little and would miss the score; stairs and errands never last this long this hard.
        if above >= Double(hardAboveResting), minutes >= 25 { return false }
        return score(minutes: minutes, above: above,
                     swing: swing(hr, start: w.startSec, end: w.endSec)) <= secondWorkoutScore
    }

    private static func score(minutes: Double, above: Double, swing: Double) -> Double {
        fit.minutes * log(minutes) + fit.above * above + fit.swing * swing + fit.bias
    }

    /// The hard part is where the smoothed heart rate holds this share of the stretch's own top effort.
    static let coreShare = 0.65
    /// Its floor above resting, for a stretch whose top effort is low.
    static let coreFloorAboveResting = 35.0
    /// Hard minutes this far apart belong to one workout, so rests under this many minutes stay inside it.
    static let joinWithinMinutes = 8
    private static let minCoreMinutes = 12
    private static let smoothingHalfWidth = 4   // minutes either side

    /// The workouts in one flagged stretch, oldest first; usually one or none. `hr` may cover more than the
    /// stretch and must be in time order.
    static func workouts(in stretch: DetectedWorkout, hr: [(ts: Int, bpm: Int)], restingBpm: Int?) -> [DetectedWorkout] {
        let rest = restingBpm ?? AutoWorkoutDetector.defaultRestingHR
        let samples = hr.filter { $0.ts >= stretch.startSec && $0.ts <= stretch.endSec }
        return cores(samples, start: stretch.startSec, end: stretch.endSec, rest: Double(rest))
            .compactMap { summary(samples, start: $0.start, end: $0.end) }
            .filter { passes($0, rest: rest, swing: swing(samples, start: $0.workout.startSec, end: $0.workout.endSec)) }
            .map(\.workout)
    }

    private typealias Summary = (workout: DetectedWorkout, avg: Double)

    private static func passes(_ s: Summary, rest: Int, swing: Double) -> Bool {
        let above = s.avg - Double(rest)
        let minutes = Double(s.workout.endSec - s.workout.startSec) / 60
        if above >= Double(hardAboveResting), s.workout.peakBpm >= rest + hardAboveResting { return true }
        return score(minutes: minutes, above: above, swing: swing) > 0
    }

    /// How far the heart rate moves within a few minutes: the spread of its half-minute averages around their
    /// own five-minute trend. Sets and intervals swing; a desk, a film or a stroll does not.
    static func swing(_ samples: [(ts: Int, bpm: Int)], start: Int, end: Int) -> Double {
        var sums: [Int: (sum: Int, n: Int)] = [:]
        for s in samples where s.ts >= start && s.ts <= end {
            sums[(s.ts - start) / 30, default: (0, 0)].sum += s.bpm
            sums[(s.ts - start) / 30, default: (0, 0)].n += 1
        }
        let means = sums.sorted { $0.key < $1.key }.map { Double($0.value.sum) / Double($0.value.n) }
        guard means.count > 1 else { return 0 }
        let off = means.indices.map { i -> Double in
            let near = means[max(0, i - 5)...min(means.count - 1, i + 5)]
            return means[i] - near.reduce(0, +) / Double(near.count)
        }
        let mean = off.reduce(0, +) / Double(off.count)
        return (off.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(off.count)).squareRoot()
    }

    private static func summary(_ samples: [(ts: Int, bpm: Int)], start: Int, end: Int) -> Summary? {
        let bpms = samples.filter { $0.ts >= start && $0.ts <= end }.map(\.bpm)
        guard end > start, let peak = bpms.max() else { return nil }
        let avg = Double(bpms.reduce(0, +)) / Double(bpms.count)
        return (DetectedWorkout(startSec: start, endSec: end, avgBpm: Int(avg.rounded()), peakBpm: peak,
                                durationMin: (end - start) / 60), avg)
    }

    /// The runs of minutes whose smoothed heart rate holds the bar set by the stretch's own top effort.
    private static func cores(_ samples: [(ts: Int, bpm: Int)], start: Int, end: Int,
                              rest: Double) -> [(start: Int, end: Int)] {
        let count = (end - start + 59) / 60
        guard count > 0, let first = samples.first else { return [] }
        var sums = [Int](repeating: 0, count: count), counts = sums
        for s in samples {
            let m = (s.ts - start) / 60
            guard m >= 0, m < count else { continue }   // the end second itself can open one more minute
            sums[m] += s.bpm
            counts[m] += 1
        }
        // A minute with no reading keeps the one before it.
        var last = Double(first.bpm)
        let perMinute = (0..<count).map { m -> Double in
            if counts[m] > 0 { last = Double(sums[m]) / Double(counts[m]) }
            return last
        }
        let smooth = (0..<count).map { m -> Double in
            let window = perMinute[max(0, m - smoothingHalfWidth)...min(count - 1, m + smoothingHalfWidth)]
            return window.reduce(0, +) / Double(window.count)
        }
        // Top effort: the level held for the 20 hardest minutes, or the hardest tenth of a short stretch.
        let ranked = smooth.sorted()
        let top = (count <= 40 ? ranked[min(count - 1, count * 9 / 10)] : ranked[count - 20]) - rest
        let bar = rest + max(coreFloorAboveResting, coreShare * top)

        var runs: [(first: Int, last: Int)] = []
        for m in 0..<count where smooth[m] >= bar {
            if let open = runs.last, m - open.last <= joinWithinMinutes { runs[runs.count - 1].last = m } else { runs.append((m, m)) }
        }
        return runs.filter { $0.last - $0.first + 1 >= minCoreMinutes }
            .map { (start + $0.first * 60, min(end, start + ($0.last + 1) * 60)) }
    }
}
