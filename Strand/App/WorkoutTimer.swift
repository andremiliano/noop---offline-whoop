import Foundation
import Combine

/// The running training clock behind `WorkoutTimerSheet`, owned by `AppModel` so closing the sheet does not
/// stop it. Time comes from the wall clock (start, minus paused time), never from counting ticks, and cues
/// are checked on a half-second timer while the app is up AND on every heart-rate sample (`AppModel` feeds
/// `tick()`), which keeps arriving with the phone locked during a workout. A cue more than `lateLimitSec`
/// overdue (the phone slept through it) is skipped rather than fired late, so a wake never sets off a burst.
@MainActor
final class WorkoutTimer: ObservableObject {
    static let configKey = "workoutTimer.config"
    static let lateLimitSec = 5

    @Published private(set) var config: WorkoutTimerConfig
    @Published private(set) var startedAt: Date?
    @Published private(set) var pausedAt: Date?
    @Published private(set) var finished = false
    /// Bumped on every tick so the sheet's clock redraws.
    @Published private(set) var now = Date()

    /// Sends a strap buzz of `loops` repeats. Set by `AppModel`.
    var buzz: (UInt8) -> Void = { _ in }

    private var pausedTotal: TimeInterval = 0
    private var schedule: [WorkoutTimerPlan.ScheduledCue] = []
    private var segments: [WorkoutTimerPlan.Segment] = []
    private var nextCue = 0
    private var ticker: AnyCancellable?
    /// The wall-clock log of this run (see `WorkoutTimerLog`), and the last section written to it.
    private var run: WorkoutTimerRun?
    private var loggedSegment = -1
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        config = defaults.data(forKey: Self.configKey)
            .flatMap { try? JSONDecoder().decode(WorkoutTimerConfig.self, from: $0) } ?? WorkoutTimerConfig()
    }

    var isActive: Bool { startedAt != nil && !finished }
    var isPaused: Bool { pausedAt != nil }

    func elapsed(at date: Date = Date()) -> Int {
        guard let startedAt else { return 0 }
        let paused = pausedTotal + (pausedAt.map { date.timeIntervalSince($0) } ?? 0)
        return max(0, Int(date.timeIntervalSince(startedAt) - paused))
    }

    /// The segment running at `date` and the seconds left in it; nil when idle or finished.
    func current(at date: Date = Date()) -> (segment: WorkoutTimerPlan.Segment, remaining: Int)? {
        guard isActive else { return nil }
        let e = elapsed(at: date)
        guard let s = segments.first(where: { e >= $0.start && e < $0.end }) else { return nil }
        return (s, s.end - e)
    }

    var totalSeconds: Int { segments.last?.end ?? 0 }

    /// What the Lock Screen shows of the clock: the section running, when it ends on the wall clock, the
    /// one after it, and (paused) the seconds left. `index` changes exactly when the section does.
    struct Banner: Equatable {
        let index: Int
        let segment: WorkoutTimerPlan.Segment
        let next: WorkoutTimerPlan.Segment?
        let ends: Date?
        let pausedLeft: Int?
    }

    func banner(at date: Date = Date()) -> Banner? {
        guard isActive else { return nil }
        let e = elapsed(at: date)
        guard let i = segments.firstIndex(where: { e >= $0.start && e < $0.end }) else { return nil }
        let s = segments[i]
        let left = s.end - e
        return Banner(index: i, segment: s, next: i + 1 < segments.count ? segments[i + 1] : nil,
                      ends: isPaused ? nil : date.addingTimeInterval(Double(left)),
                      pausedLeft: isPaused ? left : nil)
    }

    func save(_ config: WorkoutTimerConfig, defaults: UserDefaults = .standard) {
        self.config = config
        if let data = try? JSONEncoder().encode(config) { defaults.set(data, forKey: Self.configKey) }
    }

    func start(_ config: WorkoutTimerConfig, at date: Date = Date()) {
        save(config)
        segments = WorkoutTimerPlan.segments(config)
        schedule = WorkoutTimerPlan.cues(config)
        nextCue = 0
        pausedTotal = 0
        pausedAt = nil
        finished = false
        startedAt = date
        run = WorkoutTimerRun(startTs: Int(date.timeIntervalSince1970), endTs: nil, marks: [])
        loggedSegment = -1
        ticker = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()
            .sink { [weak self] in self?.tick(now: $0) }
        tick(now: date)
    }

    func togglePause(at date: Date = Date()) {
        guard isActive else { return }
        if let p = pausedAt { pausedTotal += date.timeIntervalSince(p); pausedAt = nil } else { pausedAt = date }
        now = date
    }

    func stop(at date: Date = Date()) {
        endLog(at: date)
        ticker = nil
        startedAt = nil
        pausedAt = nil
        finished = false
        schedule = []
        segments = []
    }

    /// Fire every cue now due, once. Overdue by more than `lateLimitSec` → skipped silently.
    func tick(now date: Date = Date()) {
        now = date
        guard isActive, !isPaused else { return }
        let e = elapsed(at: date)
        logSections(elapsed: e, at: date)
        while nextCue < schedule.count, schedule[nextCue].at <= e {
            let due = schedule[nextCue]
            nextCue += 1
            if e - due.at <= Self.lateLimitSec {
                let loops = WorkoutTimerPlan.buzz(for: due.cue, in: config).loops
                if loops > 0 { buzz(loops) }
            }
            if due.cue == .finish {
                finished = true
                ticker = nil
                endLog(at: date.addingTimeInterval(-Double(e - due.at)))
            }
        }
    }

    /// Write every section begun since the last tick, each at the wall time it began (now minus how far
    /// into it the clock already is), so a phone that slept through a section still logs it in place.
    private func logSections(elapsed e: Int, at date: Date) {
        guard var r = run, let idx = segments.lastIndex(where: { $0.start <= e }) else { return }
        guard idx > loggedSegment else { return }
        for i in (loggedSegment + 1)...idx {
            let s = segments[i]
            let kind: String
            switch s.kind {
            case .work: kind = "work"
            case .rest: kind = "rest"
            case .blockRest: kind = "blockRest"
            }
            r.marks.append(.init(ts: Int(date.timeIntervalSince1970) - (e - s.start), kind: kind,
                                 name: s.name, step: s.step, block: s.block))
        }
        loggedSegment = idx
        run = r
        WorkoutTimerLog.save(r, defaults)
    }

    private func endLog(at date: Date) {
        guard var r = run, r.endTs == nil else { return }
        if !r.marks.isEmpty {
            r.endTs = Int(date.timeIntervalSince1970)
            WorkoutTimerLog.save(r, defaults)
        }
        run = r
    }
}
