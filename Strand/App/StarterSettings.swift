import Foundation
import StrandDesign

/// The display and tracking choices a brand-new install of this build starts with, so a tester opens the
/// same app the builder uses. Written once, before onboarding; an existing install is never touched and
/// every value stays changeable in Settings.
///
/// Left out on purpose, because the new person has to decide them: anything about AI providers or data
/// consent, the Rhythm view (its own disclaimer), writing estimated blood oxygen to Apple Health, the
/// morning brief (needs notification permission), backups, alarms and the body profile.
enum StarterSettings {
    static let seededKey = "noop.starterSettingsSeeded"

    static let values: [String: Any] = [
        // Look
        AppearanceMode.storageKey: AppearanceMode.dark.rawValue,
        ChartStyle.storageKey: ChartStyle.whoop.rawValue,
        AccentColor.storageKey: AccentColor.whoopBlue.rawValue,
        "noop.showDayCycleBackground": false,
        // Today and Sleep layout
        GlanceLayoutPrefs.enabledKey: true,
        GlanceLayoutPrefs.experimentalKey: true,
        "today.keyMetrics": "charge,effort,rest,hrv,restingHr,bloodOxygen,respiratory,steps,weight,calories",
        "today.keyMetricsWindowDays": 7,
        "today.dashboardCards": #"["stress","fitnessAge","vitality","steps","vo2max","bloodOxygen","calories","skinTemp"]"#,
        "today.sectionOrder": "hero,liveSession,synthesis,keyMetrics,workouts,heartRate,recoveryVitals,yourCards,menstrualCycle,journal,addedCards",
        "sleep.sectionOrder": "sleepMarks,stages,bodyClock,nightDetail,sleepDebt,stagesVsTypical,asleepDuration",
        UnitPrefs.liveActivityKey: false,
        // Tracking
        HydrationStore.enabledKey: true,
        PuffinExperiment.defaultsKey: true,
        PuffinExperiment.banisterEffortKey: true,
        PuffinExperiment.keepRealtimeForDataKey: true,
        PuffinExperiment.continuousHrvOvernightOnlyKey: true,
        PuffinExperiment.motionAwareWakeKey: true,
        PuffinExperiment.autoDetectWorkoutsKey: true,
        PuffinExperiment.spo2CandidateDisplayKey: true,
        "behavior.illnessWatch": true,
        "notif.masterEnabled": true,
        "inactivity.enabled": true,
        "inactivity.activeEndMinutes": 1050,
    ]

    /// Fresh means onboarding has never finished here. A key that already has a value is kept.
    static func seedIfFresh(_ defaults: UserDefaults = .standard) {
        guard defaults.object(forKey: seededKey) == nil else { return }
        defaults.set(true, forKey: seededKey)
        guard defaults.object(forKey: "noop.onboarded") == nil else { return }
        for (key, value) in values where defaults.object(forKey: key) == nil {
            defaults.set(value, forKey: key)
        }
    }
}
