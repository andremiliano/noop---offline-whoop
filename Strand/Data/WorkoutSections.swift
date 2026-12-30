import Foundation

/// A finished workout cut into its sections, for the workout page. Two sources, in this order:
///   1. the training clock, when one ran during the workout: its own sections, with the names typed into
///      it; an unnamed work section is described by how the wearer moved in it;
///   2. movement alone, when the window has step cadence: running, walking and on-the-spot stretches.
/// Movement sections are estimates and say so; with no cadence there are none (wrist motion on a WHOOP
/// 4.0 is too sparse to tell a run from a station, #345). What each section WAS (bike, SkiErg, wall balls)
/// is the wearer's tap, helped by `WorkoutTagSuggest`; nothing assumes a fixed order.
enum WorkoutSections {
    /// One bin of the workout (`binSec` long) with what was measured in it.
    struct Bin: Equatable {
        let start: Int
        /// Steps in the bin; nil when nothing counted steps.
        let steps: Double?
    }

    enum Move: Equatable { case run, walk, still }

    enum Label: Equatable {
        /// A name typed into the timer.
        case named(String)
        case interval(Int)
        case rest
        case move(Move)
    }

    struct Section: Equatable {
        let start: Int
        let end: Int
        let label: Label
        /// How the wearer moved in it, when cadence was measured.
        let move: Move?
        /// True when the section and its label come from movement rather than from the timer.
        let estimated: Bool
        var seconds: Int { end - start }
    }

    static let binSec = 30
    /// Steps per minute at or above which a bin is running, and below which it is not walking.
    static let runCadence = 135.0
    static let walkCadence = 50.0
    /// A stretch shorter than this is folded into its neighbours.
    static let minSectionSec = 60

    static func move(stepsPerMinute spm: Double) -> Move {
        spm >= runCadence ? .run : (spm >= walkCadence ? .walk : .still)
    }

    /// The dominant movement over [from, to), weighted by overlap; nil without cadence there.
    static func move(in bins: [Bin], from: Int, to: Int) -> Move? {
        var steps = 0.0, covered = 0
        for b in bins {
            let lo = max(b.start, from), hi = min(b.start + binSec, to)
            guard hi > lo, let s = b.steps else { continue }
            steps += s * Double(hi - lo) / Double(binSec)
            covered += hi - lo
        }
        guard covered >= min(binSec, max(1, to - from) / 2) else { return nil }
        return move(stepsPerMinute: steps / Double(covered) * 60)
    }

    // MARK: - From the training clock

    static func fromTimer(_ run: WorkoutTimerRun, workoutStart: Int, workoutEnd: Int, bins: [Bin]) -> [Section] {
        let end = min(run.endTs ?? workoutEnd, workoutEnd)
        var out: [Section] = []
        for (i, m) in run.marks.enumerated() {
            let lo = max(m.ts, workoutStart)
            let hi = min(i + 1 < run.marks.count ? run.marks[i + 1].ts : end, end)
            guard hi > lo else { continue }
            let moved = move(in: bins, from: lo, to: hi)
            let label: Label
            if m.kind != "work" {
                label = .rest
            } else if let name = m.name?.trimmingCharacters(in: .whitespaces), !name.isEmpty {
                label = .named(name)
            } else if let moved {
                label = .move(moved)
            } else {
                label = .interval(m.step)
            }
            out.append(Section(start: lo, end: hi, label: label, move: moved, estimated: false))
        }
        return out
    }

    // MARK: - From movement

    static func fromMovement(_ bins: [Bin], workoutStart: Int, workoutEnd: Int) -> [Section] {
        let counted = bins.filter { $0.steps != nil }
        guard !counted.isEmpty, counted.count * 2 >= bins.count else { return [] }
        // Runs of equal movement, a bin without cadence carrying the previous movement.
        var runs: [(move: Move, start: Int, end: Int)] = []
        var last: Move = .still
        for b in bins.sorted(by: { $0.start < $1.start }) {
            let m = b.steps.map { move(stepsPerMinute: $0 * 60 / Double(binSec)) } ?? last
            last = m
            let s = max(b.start, workoutStart), e = min(b.start + binSec, workoutEnd)
            guard e > s else { continue }
            if let r = runs.last, r.move == m, r.end == s { runs[runs.count - 1].end = e }
            else { runs.append((m, s, e)) }
        }
        // Fold short blips into the neighbour before them (or after, for the first), then re-join.
        var changed = true
        while changed && runs.count > 1 {
            changed = false
            if let i = runs.indices.min(by: { (runs[$0].end - runs[$0].start) < (runs[$1].end - runs[$1].start) }),
               runs[i].end - runs[i].start < minSectionSec {
                if i > 0 { runs[i - 1].end = runs[i].end } else { runs[1].start = runs[0].start }
                runs.remove(at: i)
                var joined: [(move: Move, start: Int, end: Int)] = []
                for r in runs {
                    if let l = joined.last, l.move == r.move { joined[joined.count - 1].end = r.end }
                    else { joined.append(r) }
                }
                runs = joined
                changed = true
            }
        }
        guard runs.count >= 2 else { return [] }

        return runs.map { Section(start: $0.start, end: $0.end, label: .move($0.move), move: $0.move, estimated: true) }
    }

    /// The sections for a workout: the training clock's when one overlapped it, else movement's.
    static func sections(workoutStart: Int, workoutEnd: Int, timerRuns: [WorkoutTimerRun], bins: [Bin]) -> [Section] {
        if let run = timerRuns.max(by: { overlap($0, workoutStart, workoutEnd) < overlap($1, workoutStart, workoutEnd) }),
           overlap(run, workoutStart, workoutEnd) > 0 {
            let s = fromTimer(run, workoutStart: workoutStart, workoutEnd: workoutEnd, bins: bins)
            if s.count >= 2 { return s }
        }
        return fromMovement(bins, workoutStart: workoutStart, workoutEnd: workoutEnd)
    }

    private static func overlap(_ r: WorkoutTimerRun, _ from: Int, _ to: Int) -> Int {
        let end = r.endTs ?? (r.marks.last?.ts ?? r.startTs)
        return max(0, min(end, to) - max(r.startTs, from))
    }

    // MARK: - Recovery in the rests

    /// How far the heart rate fell in each rest of at least 20 s, in bpm, in order: the highest reading
    /// around the rest's start (10 s either side, the end of the work) less the average of its last 5 s.
    /// A rest without readings at both ends is left out rather than guessed.
    static func restDrops(_ sections: [Section], hr: [(ts: Int, bpm: Double)]) -> [Int] {
        sections.compactMap { s in
            guard s.label == .rest, s.seconds >= 20 else { return nil }
            let top = hr.filter { $0.ts >= s.start - 10 && $0.ts <= s.start + 10 }.map(\.bpm).max()
            let tail = hr.filter { $0.ts >= s.end - 5 && $0.ts < s.end }.map(\.bpm)
            guard let top, !tail.isEmpty else { return nil }
            return Int((top - tail.reduce(0, +) / Double(tail.count)).rounded())
        }
    }

    /// Steps falling in [from, to) from interval samples, each counted pro rata to its overlap.
    static func steps(in samples: [(start: Int, end: Int, count: Double)], from: Int, to: Int) -> Double {
        samples.reduce(0) { n, s in
            guard s.end > s.start else { return n + (s.start >= from && s.start < to ? s.count : 0) }
            let o = min(to, s.end) - max(from, s.start)
            return o > 0 ? n + s.count * Double(o) / Double(s.end - s.start) : n
        }
    }

    // MARK: - Efforts read from heart rate

    /// The efforts in a session without a training clock (sets, intervals, stations), read from the heart
    /// rate alone: it climbs during work and falls in rest, so each rise and fall of at least `swingBpm`
    /// is one effort. Count, spacing, and how far the heart rate fell after each are what this can say;
    /// it cannot say what the effort was.
    struct Efforts: Equatable {
        /// Peak time and bpm of each effort, in order.
        let peaks: [(ts: Int, bpm: Double)]
        /// bpm fallen from each peak to the trough after it (one fewer than peaks when the session ended
        /// on a peak).
        let drops: [Int]
        var count: Int { peaks.count }
        /// Median seconds from one peak to the next.
        var medianSpacing: Int? {
            let gaps = zip(peaks.dropFirst(), peaks).map { $0.ts - $1.ts }.sorted()
            return gaps.isEmpty ? nil : gaps[gaps.count / 2]
        }
        static func == (a: Efforts, b: Efforts) -> Bool {
            a.drops == b.drops && a.peaks.map(\.ts) == b.peaks.map(\.ts) && a.peaks.map(\.bpm) == b.peaks.map(\.bpm)
        }
    }

    static let swingBpm = 12.0

    /// Nil under three efforts: a steady session has no rises and falls to count.
    static func efforts(_ hr: [(ts: Int, bpm: Double)], swingBpm: Double = swingBpm) -> Efforts? {
        guard hr.count >= 10, let t0 = hr.first?.ts else { return nil }
        // 10-second means, then a three-point average: single-beat noise never reads as an effort.
        var bins: [Int: (Double, Int)] = [:]
        for p in hr { let k = (p.ts - t0) / 10; let b = bins[k] ?? (0, 0); bins[k] = (b.0 + p.bpm, b.1 + 1) }
        let raw = bins.keys.sorted().map { (ts: t0 + $0 * 10, bpm: bins[$0]!.0 / Double(bins[$0]!.1)) }
        let series = raw.indices.map { i -> (ts: Int, bpm: Double) in
            let w = raw[max(0, i - 1)...min(raw.count - 1, i + 1)]
            return (raw[i].ts, w.reduce(0) { $0 + $1.bpm } / Double(w.count))
        }
        // Zigzag with hysteresis: a peak is confirmed when the rate falls `swingBpm` below it, a trough
        // when it rises `swingBpm` above.
        var peaks: [(ts: Int, bpm: Double)] = [], troughs: [Double] = []
        var hi = series[0], lo = series[0]
        var rising = true
        for p in series.dropFirst() {
            if rising {
                if p.bpm > hi.bpm { hi = p }
                if hi.bpm - p.bpm >= swingBpm { peaks.append(hi); rising = false; lo = p }
            } else {
                if p.bpm < lo.bpm { lo = p }
                if p.bpm - lo.bpm >= swingBpm { troughs.append(lo.bpm); rising = true; hi = p }
            }
        }
        if !rising { troughs.append(lo.bpm) }
        guard peaks.count >= 3 else { return nil }
        let drops = zip(peaks, troughs).map { Int(($0.bpm - $1).rounded()) }
        return Efforts(peaks: peaks, drops: drops)
    }
}
