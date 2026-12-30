import WidgetKit
import SwiftUI

/// The widget extension entry point. Bundles the glanceable widget, the live-HR Live Activity,
/// the K10 Coach brief widget (stored morning brief on Lock Screen / Home Screen), the
/// heart-rate trace widget (#1957), the stress curve widget (#2040), the Lift Log session
/// Live Activity, the strap-sync Live Activity, and the single-purpose Score, Body Age, Sleep, Steps,
/// Recovery and Last workout widgets (`GlanceWidgets`).
@main
struct NOOPWidgetBundle: WidgetBundle {
    init() { WidgetStyle.apply() }

    var body: some Widget {
        NOOPWidget()
        NOOPLiveActivity()
        CoachBriefWidget()
        HeartRateWidget()
        StressWidget()
        LiftLiveActivity()
        SyncLiveActivity()
        ScoreWidget()
        AllScoresWidget()
        BodyTodayWidget()
        BodyAgeWidget()
        SleepWidget()
        StepsWidget()
        RecoveryWidget()
        LastWorkoutWidget()
    }
}
