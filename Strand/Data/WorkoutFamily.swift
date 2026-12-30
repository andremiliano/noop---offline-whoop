import Foundation
import WhoopStore

/// What kind of training a sport is, which decides what its workout page leads with. A run is read by its
/// pace and cadence, a ride by its speed, a swim by pace per 100, a row by its 500 m split (the rowing
/// standard), strength and interval work by time spent hard, and yoga-type sessions by how calm they were.
enum WorkoutFamily: Equatable {
    case run, walk, ride, swim, row, strength, intervals, mindBody, multisport, sport, other

    static func of(_ sport: String) -> WorkoutFamily {
        let s = sport.lowercased().trimmingCharacters(in: .whitespaces)
        if let exact = table[s] { return exact }
        // Free-typed names: the obvious words, then a plain ball/court sport.
        if s == "detected" || s == "other" || s.isEmpty { return .other }
        if s.contains("swim") { return .swim }
        if s.contains("run") || s.contains("jog") { return .run }
        if s.contains("walk") || s.contains("hike") || s.contains("ruck") { return .walk }
        if s.contains("cycl") || s.contains("bike") || s.contains("ride") || s.contains("spin") { return .ride }
        if s.contains("row") { return .row }
        if s.contains("lift") || s.contains("strength") || s.contains("weight") { return .strength }
        return .sport
    }

    private static let table: [String: WorkoutFamily] = {
        var t: [String: WorkoutFamily] = [:]
        func add(_ f: WorkoutFamily, _ names: String...) { names.forEach { t[$0] = f } }
        add(.run, "running", "treadmill run")
        add(.walk, "walking", "treadmill walk", "hiking", "nordic walking", "rucking", "snowshoeing", "stairs",
            "stair climber")
        add(.ride, "cycling", "indoor cycle", "mountain biking", "spinning")
        add(.swim, "pool swim", "open-water swim", "swimming")
        add(.row, "rowing", "row machine")
        add(.strength, "strength", "weightlifting", "bodybuilding", "powerlifting", "strength trainer",
            "calisthenics", "core training")
        add(.intervals, "hiit", "crossfit", "boot camp", "hyrox", "elliptical", "jump rope", "boxing",
            "kickboxing", "muay thai", "martial arts", "jiu jitsu", "judo")
        add(.mindBody, "yoga", "pilates", "stretching", "meditation", "breathwork")
        add(.multisport, "triathlon")
        add(.other, "other", "detected", "gaming")
        return t
    }()

    /// Distance-led families: their page leads with distance and a pace or speed.
    var isDistanceLed: Bool { [.run, .walk, .ride, .swim, .row].contains(self) }

    /// Swim pace per 100 m (or 100 yd in imperial), "1:52 /100m". nil without a distance or a time.
    static func swimPace(seconds: Double, meters: Double, imperial: Bool) -> String? {
        let unit = imperial ? 91.44 : 100.0
        guard seconds > 0, meters >= unit else { return nil }
        return clock(seconds / (meters / unit)) + (imperial ? " /100yd" : " /100m")
    }

    /// Rowing split per 500 m, "2:05 /500m" — metric everywhere, as every rowing monitor shows it.
    static func rowSplit(seconds: Double, meters: Double) -> String? {
        guard seconds > 0, meters >= 100 else { return nil }
        return clock(seconds / (meters / 500)) + " /500m"
    }

    private static func clock(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        return "\(s / 60):" + String(format: "%02d", s % 60)
    }

    /// The parts of a session recorded with the live workout's Add, around `row`: NOOP-recorded workouts
    /// that follow one another with at most `maxGapSec` between one's end and the next's start. Ordered by
    /// start; empty unless there are at least two parts.
    static func sessionParts(around row: WorkoutRow, in rows: [WorkoutRow], maxGapSec: Int = 120) -> [WorkoutRow] {
        let candidates = rows
            .filter { WorkoutSource.classify($0.source) == .manual }
            .sorted { $0.startTs < $1.startTs }
        guard let at = candidates.firstIndex(where: { $0.startTs == row.startTs && $0.sport == row.sport })
        else { return [] }
        var lo = at, hi = at
        while lo > 0, candidates[lo].startTs - candidates[lo - 1].endTs <= maxGapSec,
              candidates[lo].startTs >= candidates[lo - 1].endTs - maxGapSec { lo -= 1 }
        while hi < candidates.count - 1, candidates[hi + 1].startTs - candidates[hi].endTs <= maxGapSec,
              candidates[hi + 1].startTs >= candidates[hi].endTs - maxGapSec { hi += 1 }
        return hi > lo ? Array(candidates[lo...hi]) : []
    }
}
