#if os(iOS)
import Foundation
import ActivityKit

/// Live Activity attributes for an active live-HR / workout session. Shared between the app (which
/// starts/updates the activity) and the widget extension (which renders it on the Lock Screen and in
/// the Dynamic Island).
public struct NOOPActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var bpm: Int?
        public var recovery: Int?
        public var bonded: Bool
        // Effort / strain on NOOP's 0–100 axis (#446) — one more stat in the Dynamic Island expanded
        // region. OPTIONAL with a nil default so an activity started by an older build still decodes.
        public var effort: Int?
        /// The Effort shown (the workout's, else the day's) as text on the wearer's scale. Nil from older builds.
        public var effortText: String?
        // A workout started in the app, so the banner can name it and count its time. All OPTIONAL with nil /
        // false defaults, so an activity started by an older build still decodes and draws the plain live-HR
        // banner. `workoutStart` is when the session began: the banner counts up from it by itself
        // (`Text(_:style: .timer)`), so no per-second push is needed for the clock.
        public var workoutSport: String?
        public var workoutStart: Date?
        public var workoutPaused: Bool
        /// The session's own Effort (0-100), not the day's.
        public var workoutEffort: Int?
        /// Heart-rate zone 1…5 for the shown bpm (`HRZone`), so the banner can colour and name it. Optional:
        /// an activity started by an older build decodes without it and draws as before.
        public var zone: Int?
        /// The training clock, when one runs in the workout: what this section is ("Bench press · 3/10",
        /// "Rest"), when it ends (the banner counts down to it by itself), what comes next, and the seconds
        /// left while it is paused (no countdown then). All optional, so older activities still decode.
        public var timerTitle: String?
        public var timerEnds: Date?
        public var timerNext: String?
        public var timerRest: Bool?
        public var timerPausedLeft: Int?

        public init(bpm: Int?, recovery: Int?, bonded: Bool, effort: Int? = nil,
                    workoutSport: String? = nil, workoutStart: Date? = nil, workoutPaused: Bool = false,
                    workoutEffort: Int? = nil, zone: Int? = nil,
                    timerTitle: String? = nil, timerEnds: Date? = nil, timerNext: String? = nil,
                    timerRest: Bool? = nil, timerPausedLeft: Int? = nil, effortText: String? = nil) {
            self.effortText = effortText
            self.timerTitle = timerTitle
            self.timerEnds = timerEnds
            self.timerNext = timerNext
            self.timerRest = timerRest
            self.timerPausedLeft = timerPausedLeft
            self.bpm = bpm
            self.recovery = recovery
            self.bonded = bonded
            self.effort = effort
            self.workoutSport = workoutSport
            self.workoutStart = workoutStart
            self.workoutPaused = workoutPaused
            self.workoutEffort = workoutEffort
            self.zone = zone
        }
    }

    /// Static title shown for the session.
    public var title: String

    public init(title: String = "Live HR") {
        self.title = title
    }
}
#endif
