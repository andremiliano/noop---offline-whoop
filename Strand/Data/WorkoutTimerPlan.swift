import Foundation

/// A training clock for use inside a workout: EMOM, work/rest intervals or a countdown, optionally repeated
/// as blocks with a rest between, and a strap buzz the wearer chooses for each moment (start, switch, rest,
/// a get-ready warning, finish). Pure: the config becomes a list of segments and a schedule of cues at
/// exact seconds from the start, so the running clock only has to ask "what is due by now?".
struct WorkoutTimerConfig: Codable, Equatable {
    enum Mode: String, Codable, CaseIterable { case emom, intervals, countdown }

    /// A strap buzz: how many times the strap's one confirmed haptic pattern repeats. `off` sends nothing.
    enum Buzz: String, Codable, CaseIterable {
        case off, tap, double, triple, long
        var loops: UInt8 {
            switch self {
            case .off: return 0
            case .tap: return 1
            case .double: return 2
            case .triple: return 3
            case .long: return 5
            }
        }
    }

    var mode: Mode = .emom
    /// EMOM: one interval's length and the block's total length.
    var emomEverySec = 60
    var emomTotalSec = 600
    /// Intervals.
    var workSec = 40
    var restSec = 20
    var rounds = 8
    /// Countdown.
    var countdownSec = 1_200
    /// The whole plan repeated this many times, with `blockRestSec` between.
    var blocks = 1
    var blockRestSec = 120
    /// Seconds before each change to warn, 0 for none.
    var warningSec = 10
    /// Optional names that alternate on the work segments (odd / even), one list PER BLOCK, since a session
    /// like 3 × EMOM 10′ changes exercises each block (Ski / Burpee, then Row / Wall balls, …). A block with
    /// no list of its own uses the last one given.
    var names: [[String]] = []

    var startBuzz: Buzz = .triple
    var switchBuzz: Buzz = .double
    var restBuzz: Buzz = .tap
    var warningBuzz: Buzz = .tap
    var finishBuzz: Buzz = .long
}

enum WorkoutTimerPlan {
    enum Kind: Equatable { case work, rest, blockRest }

    struct Segment: Equatable {
        let kind: Kind
        let start: Int
        let seconds: Int
        /// 1-based position of this work segment inside its block (minute 3 of an EMOM, round 3 of 8).
        let step: Int
        let stepsInBlock: Int
        /// 1-based block.
        let block: Int
        /// The alternating name for a work segment, when names were given.
        let name: String?
        var end: Int { start + seconds }
    }

    enum Cue: Equatable { case start, switchExercise, rest, warning, finish }

    struct ScheduledCue: Equatable {
        let at: Int
        let cue: Cue
    }

    static func segments(_ c: WorkoutTimerConfig) -> [Segment] {
        var out: [Segment] = []
        var t = 0
        let lists = c.names.map { $0.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        let blocks = max(1, c.blocks)
        for b in 1...blocks {
            let names = lists.isEmpty ? [] : lists[min(b, lists.count) - 1]
            var core: [(Kind, Int)] = []
            switch c.mode {
            case .emom:
                let every = max(5, c.emomEverySec)
                core = Array(repeating: (.work, every), count: max(1, c.emomTotalSec / every))
            case .intervals:
                for r in 0..<max(1, c.rounds) {
                    core.append((.work, max(1, c.workSec)))
                    if r < max(1, c.rounds) - 1, c.restSec > 0 { core.append((.rest, c.restSec)) }
                }
            case .countdown:
                core = [(.work, max(1, c.countdownSec))]
            }
            let steps = core.filter { $0.0 == .work }.count
            var step = 0
            for (kind, secs) in core {
                if kind == .work { step += 1 }
                let name = kind == .work && !names.isEmpty ? names[(step - 1) % names.count] : nil
                out.append(Segment(kind: kind, start: t, seconds: secs, step: max(1, step), stepsInBlock: steps,
                                   block: b, name: name))
                t += secs
            }
            if b < blocks, c.blockRestSec > 0 {
                out.append(Segment(kind: .blockRest, start: t, seconds: c.blockRestSec, step: steps,
                                   stepsInBlock: steps, block: b, name: nil))
                t += c.blockRestSec
            }
        }
        return out
    }

    /// Every cue in time order. A change into work is Start (after a rest) or Switch (straight from work); a
    /// change into a rest is Rest; the end is Finish. The warning lands `warningSec` before each change and
    /// before the finish, when the segment is long enough to hold it.
    static func cues(_ c: WorkoutTimerConfig) -> [ScheduledCue] {
        let segs = segments(c)
        var out: [ScheduledCue] = []
        for (i, s) in segs.enumerated() {
            let cue: Cue
            if i == 0 { cue = .start }
            else if s.kind == .work { cue = segs[i - 1].kind == .work ? .switchExercise : .start }
            else { cue = .rest }
            out.append(ScheduledCue(at: s.start, cue: cue))
            if c.warningSec > 0, s.seconds > c.warningSec { out.append(ScheduledCue(at: s.end - c.warningSec, cue: .warning)) }
        }
        if let last = segs.last { out.append(ScheduledCue(at: last.end, cue: .finish)) }
        return out.sorted { $0.at < $1.at }
    }

    static func totalSeconds(_ c: WorkoutTimerConfig) -> Int { segments(c).last?.end ?? 0 }

    static func buzz(for cue: Cue, in c: WorkoutTimerConfig) -> WorkoutTimerConfig.Buzz {
        switch cue {
        case .start: return c.startBuzz
        case .switchExercise: return c.switchBuzz
        case .rest: return c.restBuzz
        case .warning: return c.warningBuzz
        case .finish: return c.finishBuzz
        }
    }
}

/// Timer setups saved under a name ("Intervals", "Push day"), newest first, kept on this device.
enum WorkoutTimerPresets {
    struct Preset: Codable, Equatable, Identifiable {
        var name: String
        var config: WorkoutTimerConfig
        var id: String { name }
    }

    static let key = "workoutTimer.presets"

    static func all(_ defaults: UserDefaults = .standard) -> [Preset] {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([Preset].self, from: $0) } ?? []
    }

    /// Saves under `name` (trimmed), replacing one of the same name; an empty name saves nothing.
    static func save(_ name: String, _ config: WorkoutTimerConfig, _ defaults: UserDefaults = .standard) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return }
        var list = all(defaults).filter { $0.name.caseInsensitiveCompare(n) != .orderedSame }
        list.insert(Preset(name: n, config: config), at: 0)
        write(list, defaults)
    }

    static func delete(_ name: String, _ defaults: UserDefaults = .standard) {
        write(all(defaults).filter { $0.name != name }, defaults)
    }

    private static func write(_ list: [Preset], _ defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(list), forKey: key)
    }
}
