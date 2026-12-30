import SwiftUI
import Foundation
import WhoopProtocol
import StrandAnalytics

/// Today's figures that move while the app is open: worn minutes, the strap's step count, and how fresh the
/// saved heart rate is. Read every 15 s, only while Today shows today and the app is in front (the caller's
/// `.task` loop), and incrementally: each tick reads only what arrived since the last one, so a whole day is
/// read once and then a few seconds of rows at a time.
@MainActor
final class TodayLive: ObservableObject {
    /// One reader for the app, so Today and the Steps detail state the same live count.
    static let shared = TodayLive()

    /// Live ticks as steps, with the same calibration as the day's stored total; nil without a counter.
    nonisolated static func steps(ticks: Int?, ticksPerStep: Double) -> Double? {
        ticks.map { (Double($0) / max(ticksPerStep, 0.5)).rounded() }
    }

    @Published private(set) var wornMinutes: Int?
    /// Raw strap step ticks so far today, before the ticks-per-step calibration. Nil for a strap that banks
    /// no step counter (a WHOOP 4.0's steps are a motion estimate, made with the day's other scores).
    @Published private(set) var stepTicks: Int?
    @Published private(set) var newestSavedTs: Int?

    private var day = ""
    private var worn: Set<Int> = []
    private var wornCursor = 0
    private var stepAnchor: StepSample?
    private var ticks = 0
    private var stepStart = 0
    private var onsetSeq = -1

    static let interval: UInt64 = 15_000_000_000

    func tick(repo: Repository, now: Date = Date()) async {
        let start = Int(Calendar.current.startOfDay(for: now).timeIntervalSince1970)
        let t = Int(now.timeIntervalSince1970)
        let key = Repository.localDayKey(now)
        if key != day { reset(day: key, start: start) }

        // Wear: re-read from the last counted minute (its bucket may have filled in since).
        let fresh = await repo.wornMinuteStarts(from: wornCursor, to: t)
        worn = worn.filter { $0 < wornCursor }.union(fresh)
        wornCursor = max(start, (fresh.max() ?? wornCursor))
        if wornMinutes != worn.count { wornMinutes = worn.count }

        // Steps: the same wrap-aware delta sum as the day's total, carried on from the last sample.
        // They start where the stored day starts: at last night's main sleep when that setting is on, so steps
        // taken after midnight and before bed are not counted for both days.
        if repo.refreshSeq != onsetSeq {
            onsetSeq = repo.refreshSeq
            let mode = DayCycleMode.persisted(UserDefaults.standard.string(forKey: DayCycleMode.storageKey))
            let onset = mode == .sleepOnset
                ? await repo.exploreSeries(key: DayCycleIntelligenceIntegration.onsetKey, source: "my-whoop")
                    .last { $0.day == key }.map { Int($0.value) } : nil
            let begin = onset ?? start
            if begin != stepStart { stepStart = begin; stepAnchor = nil; ticks = 0 }
        }
        let from = stepAnchor.map { $0.ts + 1 } ?? stepStart
        let new = await repo.strapStepSamples(from: from, to: t)
        if !new.isEmpty {
            // Off the main actor: the first read of the day sorts tens of thousands of samples.
            let window = (stepAnchor.map { [$0] } ?? []) + new
            ticks += await Task.detached(priority: .utility) { StepsCounter.stepsInWindow(window) ?? 0 }.value
            stepAnchor = new.max { $0.ts < $1.ts }
        }
        let shownTicks = stepAnchor == nil ? nil : ticks
        if stepTicks != shownTicks { stepTicks = shownTicks }

        // Published only when it moves, so Today redraws when a figure changes, not on every tick.
        let newest = await repo.newestHrTs(from: t - 2 * 86_400, to: t)
        if newestSavedTs != newest { newestSavedTs = newest }
    }

    /// The step ticks, only when they were counted on `now`'s local day. The figures stay in memory until
    /// Today next ticks, so after midnight they are yesterday's until then: a morning brief written before
    /// Today was opened stated yesterday's steps as today's. Every reader outside Today goes through here.
    func stepTicks(on now: Date) -> Int? { day == Repository.localDayKey(now) ? stepTicks : nil }

    /// Worn minutes, under the same rule as `stepTicks(on:)`.
    func wornMinutes(on now: Date) -> Int? { day == Repository.localDayKey(now) ? wornMinutes : nil }

    private func reset(day key: String, start: Int) {
        day = key
        worn = []
        wornCursor = start
        stepAnchor = nil
        ticks = 0
        stepStart = start
        onsetSeq = -1
        wornMinutes = nil
        stepTicks = nil
    }
}


/// Observes `TodayLive` for just its content, so a tick redraws one row instead of the screen holding it.
struct TodayLiveReader<Content: View>: View {
    @ObservedObject var live: TodayLive
    @ViewBuilder var content: (TodayLive) -> Content
    var body: some View { content(live) }
}
