import Foundation

/// Per-kilometre (or per-mile) splits from a recorded route's timed GPS points, in MOVING time: a gap of
/// more than `pauseGapSec` covered slower than `pauseSpeedMps` is a stop (a pause, a red light) and counts
/// toward neither distance nor time, so a split reads how fast that stretch was run. Each boundary's time is
/// interpolated inside the segment that crosses it. A last split shorter than `minLastMeters` is dropped.
enum RouteSplits {
    struct Split: Equatable {
        /// 1-based.
        let index: Int
        let meters: Double
        let seconds: Double
        /// Wall-clock span of the split (pauses inside it included), for reading heart rate and steps.
        var startMs: Int64 = 0
        var endMs: Int64 = 0
        /// Metres climbed and descended inside it, when the points carry altitude.
        var climbM: Double? = nil
        var descentM: Double? = nil
        /// Seconds per full unit (km or mile); for a partial last split, scaled to the full unit.
        func secondsPerUnit(_ unitMeters: Double) -> Double { seconds / (meters / unitMeters) }
    }

    static let pauseGapSec = 30.0
    static let pauseSpeedMps = 0.5
    static let minLastMeters = 100.0

    static func compute(_ points: [WorkoutRoutePoint], unitMeters: Double = 1000) -> [Split] {
        guard points.count >= 2, unitMeters > 0 else { return [] }
        var splits: [Split] = []
        var doneMeters = 0.0, doneSeconds = 0.0           // inside the split being built
        var startMs = Double(points[0].tMs)
        var climb = 0.0, descent = 0.0, hasAlt = false
        func close(meters: Double, seconds: Double, at endMs: Double) {
            splits.append(Split(index: splits.count + 1, meters: meters, seconds: seconds,
                                startMs: Int64(startMs), endMs: Int64(endMs),
                                climbM: hasAlt ? climb : nil, descentM: hasAlt ? descent : nil))
            startMs = endMs
            climb = 0; descent = 0
        }
        // A long gap well under the run's own pace is a pause; one at that pace is lost GPS and still counts.
        let speeds = zip(points, points.dropFirst()).compactMap { a, b -> Double? in
            let dt = Double(b.tMs - a.tMs) / 1000
            guard dt > 0, dt <= pauseGapSec else { return nil }
            return RouteMath.haversineMeters(.init(a.lat, a.lon), .init(b.lat, b.lon)) / dt
        }.sorted()
        let pauseSpeed = max(pauseSpeedMps, speeds.isEmpty ? 0 : 0.6 * speeds[speeds.count / 2])
        for (a, b) in zip(points, points.dropFirst()) {
            let dt = Double(b.tMs - a.tMs) / 1000
            guard dt > 0 else { continue }
            var d = RouteMath.haversineMeters(.init(a.lat, a.lon), .init(b.lat, b.lon))
            if dt > pauseGapSec && d / dt < pauseSpeed { continue }   // stopped, or walked with the watch paused
            // Altitude change, shared pro rata like distance and time.
            var dz = 0.0
            if let za = a.altM, let zb = b.altM { dz = zb - za; hasAlt = true }
            var t = dt
            var at = Double(a.tMs)
            // A segment can cross one or more unit boundaries: close a split at each, pro rata.
            while doneMeters + d >= unitMeters {
                let need = unitMeters - doneMeters
                let f = need / d
                let tNeed = t * f
                let z = dz * f
                if z > 0 { climb += z } else { descent -= z }
                close(meters: unitMeters, seconds: doneSeconds + tNeed, at: at + tNeed * 1000)
                at += tNeed * 1000
                d -= need; t -= tNeed; dz -= z
                doneMeters = 0; doneSeconds = 0
            }
            if dz > 0 { climb += dz } else { descent -= dz }
            doneMeters += d; doneSeconds += t
        }
        if doneMeters >= minLastMeters {
            close(meters: doneMeters, seconds: doneSeconds, at: Double(points.last!.tMs))
        }
        return splits
    }

    /// One split with what the body did in it: average heart rate and cadence (steps a minute).
    struct Detail: Equatable {
        let split: Split
        let avgHr: Int?
        let cadence: Int?
    }

    /// Heart rate and cadence for each split, from whichever readings cover its wall-clock span. Steps
    /// come as intervals (a watch sample, a strap bin) and count pro rata to their overlap.
    static func details(_ splits: [Split], hr: [(ts: Int, bpm: Double)],
                        steps: [(start: Int, end: Int, count: Double)]) -> [Detail] {
        splits.map { s in
            let a = Double(s.startMs) / 1000, b = Double(s.endMs) / 1000
            let inSplit = hr.filter { Double($0.ts) >= a && Double($0.ts) < b }.map(\.bpm)
            let avg = inSplit.isEmpty ? nil : Int((inSplit.reduce(0, +) / Double(inSplit.count)).rounded())
            var n = 0.0, covered = 0.0
            for st in steps where st.end > st.start {
                let o = min(b, Double(st.end)) - max(a, Double(st.start))
                guard o > 0 else { continue }
                n += st.count * o / Double(st.end - st.start)
                covered += o
            }
            // Cadence only when steps cover most of the split.
            let cad = covered >= 0.6 * (b - a) && covered > 0 ? Int((n / covered * 60).rounded()) : nil
            return Detail(split: s, avgHr: avg, cadence: cad)
        }
    }

    /// Aerobic decoupling: how much the heart rate rose for the pace between the first and second half of
    /// the run, in percent (speed per beat, first half over second, less one). Under 5% reads as a well-
    /// paced aerobic run. Nil without heart rate in both halves or fewer than four splits.
    static func decouplingPct(_ d: [Detail]) -> Double? {
        let full = d.filter { $0.avgHr != nil && $0.split.seconds > 0 }
        guard full.count >= 4 else { return nil }
        let half = full.count / 2
        func ratio(_ xs: ArraySlice<Detail>) -> Double {
            let m = xs.reduce(0) { $0 + $1.split.meters }, t = xs.reduce(0) { $0 + $1.split.seconds }
            let hr = xs.reduce(0.0) { $0 + Double($1.avgHr!) * $1.split.seconds } / t
            return (m / t) / hr
        }
        let first = ratio(full.prefix(half)), second = ratio(full.suffix(full.count - half))
        return (first / second - 1) * 100
    }
}
