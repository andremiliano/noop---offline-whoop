import SwiftUI
import StrandDesign
import StrandAnalytics
import StrandImport
import WhoopStore
import Foundation
#if canImport(MapKit)
import MapKit
#endif

// MARK: - Workout detail (#410)
//
// A READ-ONLY drill-down for one tapped session, built ONLY from the locked Noop component system
// (NoopCard / ChartCard / SectionHeader / StatTile / SegmentBar idiom) so it sits in the same
// instrument-grade, Effort-amber colour world as the Workouts list it opens from.
//
//   • a header (sport displayName · date · duration) with the source badge,
//   • a 3-up StatTile strip (avg HR · max HR · calories / distance),
//   • a GPS route map when the session recorded one on-device (#524) — a MapKit map of the captured
//     polyline with start/end markers, shown only when points were actually captured,
//   • an HR-curve ChartCard fed the workout's 5-min-ish HR buckets over [startTs, endTs],
//   • an HR-zones bar — imported per-workout zones when the row carries them, else the window's raw
//     HR samples binned into age-derived %HRmax zone-minutes (honestly labelled as approximate),
//   • the session's Effort/strain contribution when one was captured.
//
// Presented as a `.sheet` wrapped in a NavigationStack by WorkoutsView — these screens aren't hosted in
// a per-screen NavigationStack, so a sheet is the in-app drill-down idiom (mirrors HealthView opening
// MetricDetailView, StressView opening Breathe).

struct WorkoutDetailView: View {
    let row: WorkoutRow

    @EnvironmentObject private var repo: Repository
    @StateObject private var profile = ProfileStore()
    @Environment(\.dismiss) private var dismiss

    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue
    @AppStorage(UnitPrefs.distanceSystemKey) private var distanceSystemRaw = ""
    private var distanceUnitSystem: UnitSystem {
        UnitPrefs.resolveDistance(
            system: UnitSystem(rawValue: unitSystemRaw) ?? .metric,
            override: distanceSystemRaw)
    }

    @AppStorage(UnitPrefs.effortScaleKey) private var effortScaleRaw = EffortScale.hundred.rawValue
    private var effortScale: EffortScale { UnitPrefs.resolveEffortScale(effortScaleRaw) }

    /// Loaded HR curve over the session window (5-min-ish bucket means). Empty until loaded.
    @State private var hrPoints: [TrendPoint] = []
    /// Per-zone MINUTES for the zones bar: imported zones (duration-weighted) when present, else the
    /// window's raw HR samples binned into age-derived %HRmax zones. nil = no zone split to show.
    @State private var zoneMinutes: [Double]? = nil
    /// True when the zones bar came from imported WHOOP percentages (vs derived from raw strap HR).
    @State private var zonesFromImport = false
    @State private var loaded = false
    /// #516: computed from the recorded workout-end + post-workout HR window. nil when the workout was
    /// not intense enough or the strap did not record enough post-workout coverage.
    @State private var heartRateRecovery: HeartRateRecovery.Result?

    /// The GPS route captured for this session on-device (#524), if any. Decoded from `RouteStore` by the
    /// row's natural key. nil = no route was recorded (honest — the map only shows when points exist).
    @State private var route: [RouteMath.LatLng] = []

    /// Drives the GPX/FIT export chooser for the recorded route.
    @State private var showRouteExport = false

    /// Steps over the session window for an on-foot sport (#398): the higher of the strap's own counter and
    /// the phone pedometer. nil = not an on-foot sport, or no step source had data for the window.
    @State private var steps: WorkoutStepReadout?
    /// Bumped when a strap sync finishes, so a page opened right after the workout fills in by itself.
    @State private var syncTick = 0
    /// A distance for a session that recorded none itself (a strap-only run): the overlapping Apple Watch
    /// workout's, else the phone pedometer's estimate. Its caption names which.
    private struct BorrowedDistance { let meters: Double; let fromWatch: Bool }
    @State private var borrowedDistance: BorrowedDistance?

    /// The row's own distance, else the borrowed one. Pace and speed read this, so they agree with the tile.
    private var distanceM: Double? { row.distanceM ?? borrowedDistance?.meters }

    /// What kind of training this was, which decides what the page leads with.
    private var family: WorkoutFamily { .of(row.sport) }

    /// A ride reads as speed; everything else with a distance as a pace.
    private var showsSpeed: Bool { family == .ride }

    /// The other parts of a session recorded with the live workout's Add, this one included, in order.
    @State private var sessionParts: [WorkoutRow] = []

    /// Per-km (or per-mile) moving-time splits from the recorded route's timed points. Empty without them.
    @State private var splits: [RouteSplits.Split] = []
    /// Each split's heart rate and cadence, beside `splits`.
    @State private var splitDetail: [RouteSplits.Detail] = []
    /// The workout cut into its training-clock sections, else estimated from cadence (`WorkoutSections`).
    @State private var sections: [WorkoutSections.Section] = []
    /// Names typed into the training clock during this workout, and the tags the wearer chose.
    @State private var timerNames: [String] = []
    @State private var tagEntry = WorkoutTagEntry(startTs: 0)
    /// The section (or the sections sharing a name) whose tag is being picked.
    @State private var pickingSections: SectionPick?
    @State private var showEverySection = false
    /// bpm the heart rate fell in each timed rest, in order.
    @State private var restDrops: [Int] = []
    /// Efforts read from the heart rate, for a strength or interval session run without the clock.
    @State private var efforts: WorkoutSections.Efforts?
    private var splitUnitMeters: Double { distanceUnitSystem == .imperial ? 1_609.344 : 1_000 }

    var body: some View {
        ScreenScaffold(title: "\(WorkoutSource.displaySport(row.sport))",
                       subtitle: "\(dateLabel(row.startTs))",
                       // PERF: chart/map-heavy column (a MapKit route map, the session HR curve, the
                       // zone-split chart and the effort card). The LazyVStack path builds the off-screen
                       // ones on demand — byte-identical layout — so a tall detail doesn't materialise the
                       // map + both charts before the header is even on screen.
                       lazy: true,
                       // The day-of-sky liquid backdrop, matching the Workouts list this detail opens from
                       // and every other liquid screen. Fixed and full-bleed; it does not scroll. This
                       // screen is presented in a sheet wrapped in a NavigationStack by WorkoutsView, so it
                       // needs no extra macOS NavigationStack of its own.
                       topBackground: liquidScaffoldSky()) {
            headerCard
            statStrip
            lowStepsNote
            sessionPartsCard
            routeCard
            splitsCard
            trainedCard
            sectionsCard
            effortsCard
            hrCurveCard
            zonesCard
            heartRateRecoveryCard
            if let strain = row.strain {
                effortCard(strain: strain)
            }
        }
        .toolbar {
            // A Done affordance for the sheet on both platforms (iOS gets the grabber too).
            ToolbarItem(placement: .cancellationAction) {
                Button("Done") { dismiss() }
            }
        }
        .task(id: syncTick) { await load() }
        .task {
            // Read through the shared model, not an observed one: it publishes about once a second (see
            // WorkoutsView's PERF note). One sync can finish in several slices, so wait for the last.
            guard let live = AppModel.shared?.live else { return }
            let synced = live.$lastSyncedAt.dropFirst().compactMap { $0 }.removeDuplicates()
                .debounce(for: .seconds(2), scheduler: DispatchQueue.main)
            for await _ in synced.values { syncTick += 1 }
        }
    }

    // MARK: - Load

    private func load() async {
        // A workout from Apple Health: read its route, heart rate and steps from Health now. The import
        // read the route once, at the first sync, before the watch had always written it, so recent runs
        // came in with no map; this fills it in (with altitude) and keeps it.
        var health: HealthWorkoutDetail?
        if WorkoutSource.classify(row.source) == .apple, let fetch = HealthWorkoutDetailSource.fetch {
            health = await fetch(row.startTs, row.endTs)
            let key = RouteStore.key(startTs: row.startTs, sport: row.sport)
            let have = RoutePointStore.load(for: key)
            if let r = health?.route, r.count >= 2,
               have == nil || (have!.allSatisfy { $0.altM == nil } && r.contains { $0.altM != nil }) {
                let ll = r.map { RouteMath.LatLng($0.lat, $0.lon) }
                RouteStore.store(WorkoutRoute(polyline: RouteMath.encode(ll), distanceM: RouteMath.totalMeters(ll),
                                              points: r),
                                 startTs: row.startTs, sport: row.sport)
            }
        }

        // #524: the GPS route, if this session recorded one on-device. A cheap UserDefaults read keyed
        // by the row's natural key (startTs + sport); decoded to points only when ≥2 were captured so the
        // map only ever draws a real route.
        let routePoints: [RouteMath.LatLng] = {
            guard let r = RouteStore.load(startTs: row.startTs, sport: row.sport) else { return [] }
            let pts = RouteMath.decode(r.polyline)
            return pts.count >= 2 ? pts : []
        }()

        // HR curve over the exact session window — a finer bucket than the 24h chart so a short run
        // still reads as a curve, not a handful of points.
        let buckets = await repo.workoutHrBuckets(from: row.startTs, to: row.endTs, source: row.source)
        let points = buckets.map { TrendPoint(date: Date(timeIntervalSince1970: TimeInterval($0.ts)), value: $0.bpm) }

        // Zones: prefer the imported per-workout percentages (a WHOOP-computed split), and only fall
        // back to deriving zone-minutes from the strap's own raw HR when the row has none — so we
        // never overwrite a real imported split with an on-device approximation.
        var minutes: [Double]?
        var fromImport = false
        if let pct = WorkoutZones.percents(row.zonesJSON) {
            let durMin = (row.durationS ?? Double(row.endTs - row.startTs)) / 60.0
            if durMin > 0 {
                minutes = pct.map { durMin * $0 / 100.0 }
                fromImport = true
            }
        }
        if minutes == nil {
            minutes = await repo.workoutZoneMinutes(from: row.startTs, to: row.endTs, zoneSet: profile.hrZoneSet,
                                                    source: row.source)
        }

        let hrr = await repo.workoutHeartRateRecovery(
            from: row.startTs, to: row.endTs, maxHR: Double(profile.hrMax), source: row.source)

        // Steps for an on-foot session (#398), computed at display time over the exact window so it
        // "fills in after sync": the higher of the strap's own counter (MG/5.0) and the phone pedometer, as
        // either can only miss steps (`WorkoutStepReadout.resolve`). Never shown for non-foot sports
        // (cycling/rowing/… have no footfalls). Both sources return nil for "no data", so an empty window
        // stays "–" rather than a fabricated 0.
        var stepReadout: WorkoutStepReadout? = nil
        if WorkoutCatalog.isOnFoot(row.sport) {
            // Same per-user ticks-per-step calibration the daily total applies (#139), floor 0.5.
            let strap = await repo.strapStepTicks(from: row.startTs, to: row.endTs)
                .map { Int((Double($0) / max(profile.stepTicksPerStep, 0.5)).rounded()) }
            let phone = await WorkoutPedometer.steps(fromSec: row.startTs, toSec: row.endTs)
            stepReadout = .resolve(strap: strap, phone: phone,
                                   seconds: row.durationS ?? Double(row.endTs - row.startTs))
        }
        let stepsTooLow = stepReadout?.tooLow == true

        // A strap-recorded session has no distance of its own. Borrow the overlapping Apple Watch workout's
        // (most of the window shared), else the phone's own estimate for an on-foot sport.
        var borrowed: BorrowedDistance? = nil
        let days = Int(Date().timeIntervalSince1970 - Double(row.startTs)) / 86_400 + 2
        let nearby = await repo.workoutRows(days: days)
            .filter { abs($0.startTs - row.startTs) < 6 * 3600 }
        let parts = WorkoutFamily.sessionParts(around: row, in: nearby)
        if (row.distanceM ?? 0) <= 0 {
            let window = Double(max(1, row.endTs - row.startTs))
            let watch = nearby
                .filter { WorkoutSource.classify($0.source) == .apple && $0.source != row.source
                          && ($0.distanceM ?? 0) > 0 }
                .map { w -> (WorkoutRow, Double) in
                    (w, Double(max(0, min(w.endTs, row.endTs) - max(w.startTs, row.startTs))) / window)
                }
                .filter { $0.1 >= 0.5 }
                .max { $0.1 < $1.1 }
            if let (w, _) = watch, let m = w.distanceM {
                borrowed = BorrowedDistance(meters: m, fromWatch: true)
            } else if WorkoutCatalog.isOnFoot(row.sport),
                      let m = await WorkoutPedometer.distanceM(fromSec: row.startTs, toSec: row.endTs), m >= 100 {
                borrowed = BorrowedDistance(meters: m, fromWatch: false)
            }
        }

        // Splits from the route's own timed points, for the sports read by pace or speed over ground.
        var computedSplits: [RouteSplits.Split] = []
        if [.run, .walk, .ride].contains(family),
           let pts = RoutePointStore.load(for: RouteStore.key(startTs: row.startTs, sport: row.sport)) {
            computedSplits = RouteSplits.compute(pts, unitMeters: splitUnitMeters)
        }

        var loadedSections = await WorkoutSectionsLoader.load(row: row, repo: repo,
                                                              stepsFromStrap: stepReadout?.fromStrap == true,
                                                              ticksPerStep: profile.stepTicksPerStep,
                                                              healthSteps: health?.steps ?? [])

        // Running, walking and standing cut from a count that missed most steps would be made up.
        if stepsTooLow, loadedSections.sections.contains(where: \.estimated) { loadedSections.sections = [] }

        // Each split's heart rate and cadence: the watch's own readings for a Health workout, else the
        // strap's samples and the step bins the sections were cut from.
        var splitDetail: [RouteSplits.Detail] = []
        if !computedSplits.isEmpty {
            var hr = (health?.heartRate ?? []).map { (ts: $0.ts, bpm: Double($0.bpm)) }
            if hr.isEmpty {
                hr = await repo.workoutHrSamples(from: row.startTs, to: row.endTs, source: row.source)
                    .map { (ts: $0.ts, bpm: Double($0.bpm)) }
            }
            let steps = (health?.steps).flatMap { $0.isEmpty ? nil : $0 }
                ?? (stepsTooLow ? [] : loadedSections.bins).compactMap { b in
                    b.steps.map { (start: b.start, end: b.start + WorkoutSections.binSec, count: $0) }
                }
            splitDetail = RouteSplits.details(computedSplits, hr: hr, steps: steps)
        }

        // How far the heart rate fell in each timed rest, from the raw samples (the chart's buckets are
        // too coarse for a 20 s rest).
        var drops: [Int] = []
        var efforts: WorkoutSections.Efforts?
        let timed = loadedSections.sections.contains(where: { $0.label == .rest })
        let effortSport = [.strength, .intervals, .multisport].contains(family)
            || row.sport.caseInsensitiveCompare("Hyrox") == .orderedSame
        if timed || effortSport {
            var raw = (health?.heartRate ?? []).map { (ts: $0.ts, bpm: Double($0.bpm)) }
            if raw.isEmpty {
                raw = await repo.workoutHrSamples(from: row.startTs, to: row.endTs, source: row.source)
                    .map { (ts: $0.ts, bpm: Double($0.bpm)) }
            }
            if timed { drops = WorkoutSections.restDrops(loadedSections.sections, hr: raw) }
            // Without a clock, the heart rate's own rises and falls are the efforts.
            else { efforts = WorkoutSections.efforts(raw) }
        }

        // A newer load (a sync finished) owns the page now.
        guard !Task.isCancelled else { return }
        await MainActor.run {
            self.restDrops = drops
            self.efforts = efforts
            self.sections = loadedSections.sections
            self.timerNames = loadedSections.timerNames
            self.tagEntry = WorkoutTagStore.autofill(WorkoutTagStore.load(startTs: row.startTs, sport: row.sport),
                                                     sections: loadedSections.sections, sport: row.sport)
            self.splits = computedSplits
            self.splitDetail = splitDetail
            self.borrowedDistance = borrowed
            self.sessionParts = parts
            self.route = routePoints
            self.hrPoints = points
            self.zoneMinutes = minutes
            self.zonesFromImport = fromImport
            self.heartRateRecovery = hrr
            self.steps = stepReadout
            self.loaded = true
        }
    }

    // MARK: - Heart-rate recovery (#516)

    @ViewBuilder private var heartRateRecoveryCard: some View {
        if let recovery = heartRateRecovery {
            VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                SectionHeader("Heart Rate Recovery", overline: "After high-intensity effort",
                              trailing: String(localized: "Peak \(recovery.endHR) bpm"))
                NoopCard(tint: StrandPalette.metricRose) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 0) {
                            recoveryStat(String(localized: "1 min"), value: recovery.after1Minute)
                            recoveryStat(String(localized: "2 min"), value: recovery.after2Minutes)
                            recoveryStat(String(localized: "5 min"), value: recovery.after5Minutes)
                        }
                        Divider().overlay(StrandPalette.hairline)
                        Text("The change from your heart rate at the end of exercise. Positive values mean your heart rate fell; a dash means the strap did not record enough data around that minute.")
                            .font(StrandFont.footnote)
                            .foregroundStyle(StrandPalette.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func recoveryStat(_ label: String, value: Int?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).strandOverline()
            Text(value.map { "\($0)" } ?? "–")
                .font(StrandFont.number(24))
                .foregroundStyle(value.map { $0 >= 0 ? StrandPalette.statusPositive
                                                     : StrandPalette.statusWarning }
                                 ?? StrandPalette.textTertiary)
            Text("bpm")
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.textTertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(value.map { String(localized: "Heart rate recovery at \(label), \($0) beats per minute") }
                            ?? String(localized: "Heart rate recovery at \(label), not available"))
    }

    // MARK: - Header

    private var headerCard: some View {
        NoopCard(tint: StrandPalette.effortColor) {
            HStack(alignment: .center, spacing: 14) {
                Image(systemName: sportSymbol(row.sport))
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(StrandPalette.effortColor)
                    .frame(width: 44, height: 44)
                    .background(StrandPalette.effortColor.opacity(0.14),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(WorkoutSource.displaySport(row.sport))
                        .font(StrandFont.title2)
                        .foregroundStyle(StrandPalette.textPrimary)
                        .lineLimit(1)
                    Text("\(dateLabel(row.startTs)) · \(timeRangeLabel(row.startTs, row.endTs))")
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textTertiary)
                    if let sources = sourcesLine {
                        Text(verbatim: sources)
                            .font(StrandFont.footnote)
                            .foregroundStyle(StrandPalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                sourceBadge(row.source, automatic: row.source == "manual" && AutoWorkoutLog.marks().contains(row.startTs))
            }
        }
    }

    // MARK: - Stat strip

    @ViewBuilder private var statStrip: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: NoopMetrics.gap)],
                  alignment: .leading, spacing: NoopMetrics.gap) {
            StatTile(label: "Duration",
                     value: durationLabel(row.durationS),
                     caption: String(localized: "active"),
                     accent: StrandPalette.effortColor)
            // What the sport is read by leads, after the time: hard minutes for strength, intervals and ball
            // sports; calm minutes and the lowest heart rate for yoga-type sessions. Distance-led sports lead
            // with their distance and pace below.
            switch family {
            case .strength, .intervals, .sport, .multisport:
                StatTile(label: "Hard minutes",
                         value: hardMinutes.map { "\(Int($0.rounded()))" } ?? "–",
                         caption: share(hardMinutes) ?? String(localized: "zones 4–5"),
                         accent: hardMinutes != nil ? StrandPalette.hrZoneColor(5) : StrandPalette.textTertiary)
            case .mindBody:
                StatTile(label: "Calm minutes",
                         value: calmMinutes.map { "\(Int($0.rounded()))" } ?? "–",
                         caption: share(calmMinutes) ?? String(localized: "zone 1"),
                         accent: calmMinutes != nil ? StrandPalette.restColor : StrandPalette.textTertiary)
                StatTile(label: "Lowest HR",
                         value: lowestHr.map { "\($0)" } ?? "–",
                         caption: lowestHr != nil ? "bpm" : nil,
                         accent: lowestHr != nil ? StrandPalette.restColor : StrandPalette.textTertiary)
            default:
                EmptyView()
            }
            if distanceM != nil {
                StatTile(label: "Distance",
                         value: distanceLabel(distanceM),
                         caption: borrowedDistance.map { $0.fromWatch ? String(localized: "from Apple Watch")
                                                                       : String(localized: "phone estimate") }
                             ?? String(localized: "covered"),
                         accent: StrandPalette.metricCyan)
            }
            // Pace (or speed, for cycling) from the distance and duration. The route card shows the same
            // figure when a GPS route exists, so the tile appears only without one — one fact, one place.
            if (distanceM ?? 0) > 0, route.isEmpty, paceLabel != "–" {
                StatTile(label: paceTitleKey,
                         value: paceLabel,
                         caption: nil,
                         accent: StrandPalette.effortBright)
            }
            if let cadence = cadenceStepsPerMinute {
                StatTile(label: "Cadence",
                         value: "\(cadence)",
                         caption: String(localized: "steps/min"),
                         accent: StrandPalette.metricCyan)
            }
            // Steps for an on-foot sport (#398). Shown for the on-foot set even before the value lands, so
            // the tile doesn't pop in; "–" until a source has data. Caption is honest about the source.
            if WorkoutCatalog.isOnFoot(row.sport) {
                StatTile(label: "Steps",
                         value: steps.map { grouped(Double($0.count)) } ?? "–",
                         caption: steps.map { $0.fromStrap ? String(localized: "strap")
                                                          : String(localized: "phone") },
                         accent: steps.map { !$0.tooLow } == true ? StrandPalette.metricCyan : StrandPalette.textTertiary)
            }
            StatTile(label: "Avg HR",
                     value: row.avgHr.map { "\($0)" } ?? "–",
                     caption: row.avgHr != nil ? "bpm" : nil,
                     accent: row.avgHr != nil ? StrandPalette.metricRose : StrandPalette.textTertiary)
            StatTile(label: "Max HR",
                     value: row.maxHr.map { "\($0)" } ?? "–",
                     caption: row.maxHr != nil ? "bpm" : nil,
                     accent: row.maxHr != nil ? StrandPalette.metricRose : StrandPalette.textTertiary)
            StatTile(label: "Calories",
                     value: row.energyKcal.map { grouped($0) } ?? "–",
                     caption: row.energyKcal != nil ? "kcal" : nil,
                     accent: row.energyKcal != nil ? StrandPalette.metricAmber : StrandPalette.textTertiary)
        }
    }

    /// Said under the tiles when the step count cannot be right.
    @ViewBuilder private var lowStepsNote: some View {
        if steps?.tooLow == true {
            Label("Steps are probably too low. The strap misses steps when your hand stays still, like on a treadmill rail, and the phone only counts when you carry it.",
                  systemImage: "exclamationmark.triangle")
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.statusWarning)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Splits

    /// One row per km (or mile): its pace (speed for a ride), a bar where longer is faster, the fastest
    /// split marked. Moving time, so a stop at a crossing does not slow the split it fell in.
    @ViewBuilder private var splitsCard: some View {
        if splits.count >= 2 {
            let perKm = splits.map { $0.seconds / ($0.meters / 1000) }
            let fastest = perKm.min() ?? 1, slowest = perKm.max() ?? 1
            let detail = splitDetail.count == splits.count ? splitDetail : []
            let showHr = detail.contains { $0.avgHr != nil }
            let showCad = family != .ride && detail.contains { $0.cadence != nil }
            VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                SectionHeader("Splits", overline: "Moving time",
                              trailing: distanceUnitSystem == .imperial ? String(localized: "per mile")
                                                                        : String(localized: "per km"))
                NoopCard(tint: StrandPalette.effortColor) {
                    VStack(spacing: NoopMetrics.space2) {
                        if showHr || showCad {
                            splitHeader(showHr: showHr, showCad: showCad)
                        }
                        ForEach(Array(splits.enumerated()), id: \.offset) { i, s in
                            splitRow(s, secPerKm: perKm[i], fastest: fastest, slowest: slowest,
                                     best: perKm[i] == fastest, detail: detail.isEmpty ? nil : detail[i],
                                     showHr: showHr, showCad: showCad)
                        }
                        splitSummary(perKm: perKm, detail: detail)
                    }
                }
            }
        }
    }

    private func splitHeader(showHr: Bool, showCad: Bool) -> some View {
        HStack(spacing: NoopMetrics.space3) {
            Spacer()
            Text(family == .ride ? "Speed" : "Pace").frame(minWidth: 70, alignment: .trailing)
            if showHr { Text("HR").frame(width: 40, alignment: .trailing) }
            if showCad { Text("Cadence").lineLimit(1).minimumScaleFactor(0.7).frame(width: 52, alignment: .trailing) }
        }
        .font(StrandFont.overline)
        .foregroundStyle(StrandPalette.textTertiary)
    }

    private func splitRow(_ s: RouteSplits.Split, secPerKm: Double, fastest: Double, slowest: Double,
                          best: Bool, detail: RouteSplits.Detail?, showHr: Bool, showCad: Bool) -> some View {
        let full = abs(s.meters - splitUnitMeters) < 1
        let value = family == .ride
            ? (UnitFormatter.speedFromKilometersPerHour((s.meters / 1000) / (s.seconds / 3600),
                                                       system: distanceUnitSystem) ?? "–")
            : UnitFormatter.paceFromSecPerKm(secPerKm, system: distanceUnitSystem)
        // Longer is faster: the slowest split still gets a visible stub.
        let share = slowest > fastest ? 0.35 + 0.65 * (slowest - secPerKm) / (slowest - fastest) : 1
        return HStack(spacing: NoopMetrics.space3) {
            Text(verbatim: full ? "\(s.index)" : distanceLabel(s.meters))
                .font(StrandFont.captionNumber)
                .foregroundStyle(StrandPalette.textSecondary)
                .frame(width: 52, alignment: .leading)
            GeometryReader { g in
                Capsule()
                    .fill(best ? StrandPalette.effortColor : StrandPalette.textTertiary.opacity(0.45))
                    .frame(width: max(6, g.size.width * share))
                    .frame(maxHeight: .infinity, alignment: .center)
            }
            .frame(height: 10)
            Text(verbatim: value)
                .font(StrandFont.captionNumber.weight(best ? .bold : .regular))
                .foregroundStyle(best ? StrandPalette.effortColor : StrandPalette.textPrimary)
                .frame(minWidth: 70, alignment: .trailing)
            if showHr {
                Text(verbatim: detail?.avgHr.map { "\($0)" } ?? "–")
                    .font(StrandFont.captionNumber)
                    .foregroundStyle(detail?.avgHr.map { StrandPalette.hrZoneColor(HRZone.zone(bpm: $0, hrMax: profile.hrMax) ?? 1) }
                                     ?? StrandPalette.textTertiary)
                    .frame(width: 40, alignment: .trailing)
            }
            if showCad {
                Text(verbatim: detail?.cadence.map { "\($0)" } ?? "–")
                    .font(StrandFont.captionNumber)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .frame(width: 52, alignment: .trailing)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Under the splits: how the run was paced (second half against the first), the heart rate against the
    /// pace (decoupling), average cadence and the climbing. Each line only when its data is there.
    @ViewBuilder private func splitSummary(perKm: [Double], detail: [RouteSplits.Detail]) -> some View {
        let lines = splitSummaryLines(perKm: perKm, detail: detail)
        if !lines.isEmpty {
            Divider().overlay(StrandPalette.hairline)
            VStack(alignment: .leading, spacing: NoopMetrics.space1) {
                ForEach(lines, id: \.self) { line in
                    Text(verbatim: line)
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func splitSummaryLines(perKm: [Double], detail: [RouteSplits.Detail]) -> [String] {
        var out: [String] = []
        let full = splits.filter { abs($0.meters - splitUnitMeters) < 1 }
        if family != .ride, full.count >= 2 {
            let half = full.count / 2
            let a = full.prefix(half).reduce(0) { $0 + $1.seconds } / Double(half)
            let b = full.suffix(half).reduce(0) { $0 + $1.seconds } / Double(half)
            let diff = Int((b - a).rounded())
            let pace = UnitFormatter.paceFromSecPerKm(abs(Double(diff)) * 1000 / splitUnitMeters, system: distanceUnitSystem)
            if abs(diff) < 3 { out.append(String(localized: "Even pacing: both halves within a few seconds.")) }
            else if diff < 0 { out.append(String(localized: "Negative split: second half faster by \(pace).")) }
            else { out.append(String(localized: "Second half slower by \(pace).")) }
        }
        if let d = RouteSplits.decouplingPct(detail) {
            let pct = Int(d.rounded())
            out.append(pct <= 5
                ? String(localized: "Heart rate held with the pace (\(pct)% drift).")
                : String(localized: "Heart rate drifted \(pct)% against the pace: the effort rose more than the pace showed."))
        }
        let cad = detail.compactMap { d in d.cadence.map { (Double($0), d.split.seconds) } }
        if family != .ride, !cad.isEmpty {
            let t = cad.reduce(0) { $0 + $1.1 }
            let avg = Int((cad.reduce(0) { $0 + $1.0 * $1.1 } / t).rounded())
            out.append(String(localized: "Average cadence \(avg) steps a minute."))
        }
        let climb = splits.compactMap(\.climbM).reduce(0, +), descent = splits.compactMap(\.descentM).reduce(0, +)
        if splits.contains(where: { $0.climbM != nil }), climb >= 1 || descent >= 1 {
            out.append(String(localized: "Climbed \(Int(climb.rounded())) m, descended \(Int(descent.rounded())) m."))
        }
        return out
    }

    // MARK: - Efforts (heart rate, no clock)

    @ViewBuilder private var effortsCard: some View {
        if let e = efforts {
            VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                SectionHeader("Efforts", overline: "Read from your heart rate",
                              trailing: String(localized: "\(e.count) efforts"))
                NoopCard(tint: StrandPalette.effortColor) {
                    VStack(alignment: .leading, spacing: NoopMetrics.space2) {
                        ForEach(effortLines(e), id: \.self) { line in
                            Text(verbatim: line)
                                .font(StrandFont.subhead)
                                .foregroundStyle(StrandPalette.textPrimary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Text("Each rise and fall of your heart rate counts as one effort: a set, an interval or a station. A rest your heart rate did not drop in is not counted.")
                            .font(StrandFont.footnote)
                            .foregroundStyle(StrandPalette.textTertiary)
                    }
                }
            }
        }
    }

    private func effortLines(_ e: WorkoutSections.Efforts) -> [String] {
        var out: [String] = []
        if let gap = e.medianSpacing {
            out.append(String(localized: "About \(e.count) efforts, one every \(durationLabel(Double(gap))) or so."))
        }
        let peak = Int((e.peaks.reduce(0) { $0 + $1.bpm } / Double(e.count)).rounded())
        out.append(String(localized: "Heart rate peaked at \(peak) bpm on average."))
        if e.drops.count >= 4 {
            let avg = Int((Double(e.drops.reduce(0, +)) / Double(e.drops.count)).rounded())
            let half = e.drops.count / 2
            let first = Int((Double(e.drops.prefix(half).reduce(0, +)) / Double(half)).rounded())
            let second = Int((Double(e.drops.suffix(half).reduce(0, +)) / Double(half)).rounded())
            out.append(String(localized: "Heart rate fell \(avg) bpm a rest on average: \(first) early on, \(second) late."))
        }
        return out
    }

    // MARK: - Sections (training clock, else movement)

    /// Sections that share a name (an EMOM's alternating exercises) read as one row each with how many
    /// times, the time in total and the heart rate across them, once there are more than a handful.
    private var sectionGroups: [[WorkoutSections.Section]] {
        var order: [String] = []
        var byName: [String: [WorkoutSections.Section]] = [:]
        for s in sections {
            let k = sectionDisplayName(s)
            if byName[k] == nil { order.append(k) }
            byName[k, default: []].append(s)
        }
        return order.compactMap { byName[$0] }
    }

    /// "Heart rate fell 24 bpm a rest on average, 29 in the first half and 19 in the second": recovery that
    /// shrinks through a session is fatigue showing. Needs three rests with readings.
    private var restRecoveryLine: String? {
        guard restDrops.count >= 3 else { return nil }
        let avg = Int((Double(restDrops.reduce(0, +)) / Double(restDrops.count)).rounded())
        let half = restDrops.count / 2
        let first = Int((Double(restDrops.prefix(half).reduce(0, +)) / Double(half)).rounded())
        let second = Int((Double(restDrops.suffix(half).reduce(0, +)) / Double(half)).rounded())
        return String(localized: "Heart rate fell \(avg) bpm a rest on average: \(first) early on, \(second) late.")
    }

    private func sectionDisplayName(_ s: WorkoutSections.Section) -> String {
        tagEntry.sections.first { $0.start == s.start }?.tag.title ?? Self.sectionName(s.label)
    }

    @ViewBuilder private var sectionsCard: some View {
        if sections.count >= 2 {
            let estimated = sections.contains(where: \.estimated)
            let grouped = sections.count > 8 && !showEverySection
            let rows: [[WorkoutSections.Section]] = grouped ? sectionGroups : sections.map { [$0] }
            VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                SectionHeader("Sections",
                              overline: estimated ? LocalizedStringKey("Estimated from your steps")
                                                  : LocalizedStringKey("From your timer"),
                              trailing: String(localized: "\(sections.count) sections"))
                NoopCard(tint: StrandPalette.effortColor) {
                    VStack(alignment: .leading, spacing: NoopMetrics.space2) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { i, group in
                            Button { pickingSections = SectionPick(sections: group) } label: { sectionRow(group) }
                                .buttonStyle(.plain)
                            if i < rows.count - 1 { Divider().overlay(StrandPalette.hairline) }
                        }
                        if sections.count > 8 {
                            Button {
                                withAnimation(StrandMotion.interactive) { showEverySection.toggle() }
                            } label: {
                                Text(showEverySection ? String(localized: "Group by exercise")
                                                      : String(localized: "Show every section"))
                                    .font(StrandFont.subhead)
                                    .foregroundStyle(StrandPalette.effortColor)
                            }
                            .buttonStyle(.plain)
                        }
                        if let line = restRecoveryLine {
                            Label { Text(verbatim: line) } icon: { Image(systemName: "arrow.down.heart") }
                                .font(StrandFont.subhead)
                                .foregroundStyle(StrandPalette.textPrimary)
                        }
                        Text("Tap a section to say what it was.")
                            .font(StrandFont.footnote)
                            .foregroundStyle(StrandPalette.textTertiary)
                        if estimated {
                            Text("Read from step cadence: running, walking or on the spot.")
                                .font(StrandFont.footnote)
                                .foregroundStyle(StrandPalette.textTertiary)
                        }
                    }
                }
            }
        }
    }

    /// Average heart rate across these sections, from the session curve.
    private func sectionAvgHr(_ group: [WorkoutSections.Section]) -> Double? {
        let window = hrPoints.filter { p in
            let t = Int(p.date.timeIntervalSince1970)
            return group.contains { t >= $0.start && t < $0.end }
        }.map(\.value)
        return window.isEmpty ? nil : window.reduce(0, +) / Double(window.count)
    }

    private func sectionRow(_ group: [WorkoutSections.Section]) -> some View {
        let s = group[0]
        let tag = tagEntry.sections.first { $0.start == s.start }?.tag
        let avg = sectionAvgHr(group)
        let total = group.reduce(0) { $0 + $1.seconds }
        return HStack(spacing: NoopMetrics.space3) {
            Image(systemName: tag?.symbol ?? Self.sectionSymbol(s))
                .font(StrandFont.caption)
                .foregroundStyle(s.label == .rest ? StrandPalette.textTertiary : StrandPalette.effortColor)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: sectionDisplayName(s))
                    .font(StrandFont.subhead)
                    .foregroundStyle(StrandPalette.textPrimary)
                    .lineLimit(1)
                Text(verbatim: group.count > 1 ? String(localized: "\(group.count) times") : GlanceFormat.time(s.start))
                    .font(StrandFont.caption)
                    .foregroundStyle(StrandPalette.textTertiary)
            }
            Spacer()
            if let avg {
                Text("\(Int(avg.rounded())) bpm")
                    .font(StrandFont.captionNumber)
                    .foregroundStyle(StrandPalette.textSecondary)
            }
            Text(verbatim: durationLabel(Double(total)))
                .font(StrandFont.captionNumber)
                .foregroundStyle(StrandPalette.textPrimary)
                .frame(minWidth: 56, alignment: .trailing)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    static func sectionName(_ label: WorkoutSections.Label) -> String {
        switch label {
        case .named(let n): return n
        case .interval(let n): return String(localized: "Interval \(n)")
        case .rest: return String(localized: "Rest")
        case .move(.run): return String(localized: "Running")
        case .move(.walk): return String(localized: "Walking")
        case .move(.still): return String(localized: "On the spot")
        }
    }

    private static func sectionSymbol(_ s: WorkoutSections.Section) -> String {
        if s.label == .rest { return "pause.circle" }
        switch s.move {
        case .run: return "figure.run"
        case .walk: return "figure.walk"
        case .still: return "figure.strengthtraining.functional"
        case nil: return "timer"
        }
    }

    // MARK: - What you trained

    @ViewBuilder private var trainedCard: some View {
        if loaded {
            VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                SectionHeader("What you trained", overline: "Tap to tag")
                NoopCard(tint: StrandPalette.effortColor) {
                    WorkoutTagEditor(row: row, entry: $tagEntry, sections: sections, timerNames: timerNames)
                }
            }
            .sheet(item: $pickingSections) { pick in
                SectionTagPicker(sections: pick.sections, row: row, entry: $tagEntry,
                                 intensity: sectionAvgHr(pick.sections).map { $0 / Double(max(profile.hrMax, 1)) })
            }
        }
    }

    // MARK: - Session parts (Add)

    /// The parts of a session recorded with the live workout's Add (a Hyrox, a brick, a run then lifting):
    /// each part with its sport, time and heart rate, the combined time and calories, and a way into each.
    @ViewBuilder private var sessionPartsCard: some View {
        if sessionParts.count >= 2 {
            let total = sessionParts.reduce(0) { $0 + ($1.durationS ?? Double($1.endTs - $1.startTs)) }
            let kcal = sessionParts.compactMap(\.energyKcal).reduce(0, +)
            VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                SectionHeader("Part of a session",
                              overline: "\(sessionParts.count) parts",
                              trailing: durationLabel(total))
                NoopCard(tint: StrandPalette.effortColor) {
                    VStack(alignment: .leading, spacing: NoopMetrics.space2) {
                        ForEach(Array(sessionParts.enumerated()), id: \.offset) { i, part in
                            if part.startTs == row.startTs && part.sport == row.sport {
                                partRow(i + 1, part, current: true)
                            } else {
                                NavigationLink { WorkoutDetailView(row: part) } label: {
                                    partRow(i + 1, part, current: false)
                                }
                                .buttonStyle(.plain)
                            }
                            if i < sessionParts.count - 1 { Divider().overlay(StrandPalette.hairline) }
                        }
                        if kcal > 0 {
                            Text("\(grouped(kcal)) kcal across the session")
                                .font(StrandFont.footnote)
                                .foregroundStyle(StrandPalette.textTertiary)
                        }
                    }
                }
            }
        }
    }

    private func partRow(_ n: Int, _ part: WorkoutRow, current: Bool) -> some View {
        HStack(spacing: NoopMetrics.space3) {
            Text(verbatim: "\(n)")
                .font(StrandFont.captionNumber)
                .foregroundStyle(StrandPalette.textTertiary)
                .frame(width: 16)
            Image(systemName: WorkoutTypeIconography.systemSymbolName(for: part.sport))
                .foregroundStyle(current ? StrandPalette.effortColor : StrandPalette.textSecondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: WorkoutSource.displaySport(part.sport))
                    .font(StrandFont.body.weight(current ? .semibold : .regular))
                    .foregroundStyle(StrandPalette.textPrimary)
                Text(verbatim: timeRangeLabel(part.startTs, part.endTs))
                    .font(StrandFont.caption)
                    .foregroundStyle(StrandPalette.textTertiary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                Text(verbatim: durationLabel(part.durationS ?? Double(part.endTs - part.startTs)))
                    .font(StrandFont.captionNumber)
                    .foregroundStyle(StrandPalette.textPrimary)
                if let hr = part.avgHr {
                    Text(verbatim: "\(hr) bpm").font(StrandFont.caption).foregroundStyle(StrandPalette.metricRose)
                }
            }
            if !current {
                Image(systemName: "chevron.right").font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    // MARK: - GPS route (#524)

    /// The captured-route card: a MapKit map of the polyline with start/end markers, plus distance and
    /// pace read off the route. Shown ONLY when ≥2 points were captured — honest "no map" otherwise (a
    /// Mac with no GPS, denied permission, or a non-distance sport never produce a route).
    @ViewBuilder private var routeCard: some View {
        if route.count >= 2 {
            VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                SectionHeader("Route", overline: routeOriginLabel,
                              trailing: distanceLabel(row.distanceM))
                NoopCard(padding: 0, tint: StrandPalette.effortColor) {
                    VStack(alignment: .leading, spacing: 0) {
                        WorkoutRouteMap(points: route)
                            .frame(height: 220)
                            .clipShape(RoundedRectangle(cornerRadius: NoopMetrics.cardRadius,
                                                        style: .continuous))
                            .accessibilityLabel(routeAccessibilityLabel)
                        HStack(spacing: 0) {
                            routeStat(String(localized: "Distance"), distanceLabel(row.distanceM),
                                      tint: StrandPalette.metricCyan)
                            routeStat(paceTitle, paceLabel, tint: StrandPalette.effortBright)
                            routeStat(String(localized: "Points"), "\(route.count)", tint: StrandPalette.textSecondary)
                        }
                        .padding(NoopMetrics.cardPadding)
                    }
                }
                Text(routeDescription)
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    showRouteExport = true
                } label: {
                    Label("Export route", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(NoopButtonStyle(.secondary, fullWidth: true))
                .confirmationDialog("Export route", isPresented: $showRouteExport, titleVisibility: .visible) {
                    Button("GPX — Strava, Garmin, most apps") { exportRoute(.gpx) }
                    Button("FIT — Garmin Connect") { exportRoute(.fit) }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Save this route as a standard file you can import into Strava, Garmin Connect, and other apps.")
                }
            }
        }
    }

    /// Write the route to a GPX/FIT file and hand it to the system share sheet (or a Save panel on macOS).
    /// Points are decoded lat/lon only (the stored polyline), so the exporter interpolates per-point times
    /// across the session window and carries the workout's summary (sport, distance, calories, HR).
    ///
    /// The build + disk write run OFF the main actor (a long route is a non-trivial encode, and blocking
    /// file IO must never stall the UI); only the share-sheet present hops back to the main actor.
    @MainActor private func exportRoute(_ format: RouteExporter.Format) {
        guard route.count >= 2 else { return }
        let points = route.map { RoutePoint(lat: $0.lat, lon: $0.lon) }
        // Name the file by the workout's start (not export time) so it's stable + matches the Android twin.
        let name = "noop-route-\(row.startTs).\(format.ext)"
        let startTs = row.startTs, endTs = row.endTs, sport = row.sport
        let distanceM = row.distanceM, energyKcal = row.energyKcal, avgHr = row.avgHr, maxHr = row.maxHr
        Task.detached(priority: .userInitiated) {
            let data = RouteExporter.render(
                format, route: points, startTs: startTs, endTs: endTs, sport: sport,
                distanceM: distanceM, energyKcal: energyKcal, avgHr: avgHr, maxHr: maxHr)
            let url = NoopScratch.file(name)
            do { try data.write(to: url) } catch { return }
            await MainActor.run { FileExport.exportFile(at: url, suggestedName: name) }
        }
    }

    private func routeStat(_ title: String, _ value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title.uppercased()).strandOverline()
            Text(value)
                .font(StrandFont.number(15))
                .foregroundStyle(tint)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Avg pace from the row's GPS distance + duration, in the user's unit system: "m:ss /km" (metric) or
    /// "m:ss /mi" (imperial). "–" when distance or duration is missing/zero (pace undefined — honest).
    /// Steps per minute over the session, for an on-foot sport with a step count.
    private var cadenceStepsPerMinute: Int? {
        guard let steps, !steps.tooLow, WorkoutCatalog.isOnFoot(row.sport) else { return nil }
        let minutes = (row.durationS ?? Double(row.endTs - row.startTs)) / 60
        guard minutes >= 1 else { return nil }
        return Int((Double(steps.count) / minutes).rounded())
    }

    /// Who supplied what, stated only where it is known: the workout's own source, and the steps' source.
    /// Heart rate is not named: for an imported workout it is read from every imported source, so no
    /// single one can honestly be credited.
    private var sourcesLine: String? {
        let recordedBy: String?
        switch WorkoutSource.classify(row.source) {
        case .apple: recordedBy = String(localized: "Workout from Apple Health")
        case .whoop: recordedBy = String(localized: "Workout from your WHOOP import")
        default: recordedBy = nil
        }
        guard let recordedBy else { return nil }
        guard let steps else { return recordedBy }
        return recordedBy + " · " + (steps.fromStrap ? String(localized: "steps from your strap")
                                                     : String(localized: "steps from your phone"))
    }

    /// The pace measure the sport is read by: speed for a ride, per 100 for a swim, the 500 m split for a
    /// row, per km / mile for everything on foot.
    private var paceTitle: String {
        switch family {
        case .ride: return String(localized: "Avg speed")
        case .swim: return String(localized: "Swim pace")
        case .row: return String(localized: "Split")
        default: return String(localized: "Avg pace")
        }
    }
    private var paceTitleKey: LocalizedStringKey {
        switch family {
        case .ride: return "Avg speed"
        case .swim: return "Swim pace"
        case .row: return "Split"
        default: return "Avg pace"
        }
    }

    private var paceLabel: String {
        guard let m = distanceM, m > 0 else { return "–" }
        let secs = row.durationS ?? Double(row.endTs - row.startTs)
        guard secs > 0 else { return "–" }
        let km = m / 1000.0
        switch family {
        case .ride:
            return UnitFormatter.speedFromKilometersPerHour(km / (secs / 3600), system: distanceUnitSystem) ?? "–"
        case .swim:
            return WorkoutFamily.swimPace(seconds: secs, meters: m, imperial: distanceUnitSystem == .imperial) ?? "–"
        case .row:
            return WorkoutFamily.rowSplit(seconds: secs, meters: m) ?? "–"
        default:
            return UnitFormatter.paceFromSecPerKm(secs / km, system: distanceUnitSystem)
        }
    }

    /// Minutes in zones 4–5, the hard work in a strength, interval or ball-sport session.
    private var hardMinutes: Double? { zoneMinutes.map { $0[3] + $0[4] } }
    /// Minutes in zone 1, how much of a yoga-type session stayed calm.
    private var calmMinutes: Double? { zoneMinutes.map { $0[0] } }
    /// The lowest heart rate across the session's curve.
    private var lowestHr: Int? { hrPoints.map(\.value).min().map { Int($0.rounded()) } }

    private func share(_ minutes: Double?) -> String? {
        guard let minutes, let z = zoneMinutes else { return nil }
        let total = z.reduce(0, +)
        guard total > 0 else { return nil }
        return String(localized: "\(Int((minutes / total * 100).rounded()))% of the session")
    }

    private var routeAccessibilityLabel: String {
        let dist = distanceLabel(row.distanceM)
        return String(localized: "Map of your \(WorkoutSource.displaySport(row.sport)) route, \(dist).")
    }

    /// #1205: the route card's overline and description must be honest about where the route came
    /// from. An on-device recorded route says "Recorded on device"; an imported route (Apple Health
    /// or Health Connect) says "Imported from Apple Health" / "Imported" so the user is not told
    /// their phone recorded GPS data that actually came from another app.
    private var routeOriginLabel: LocalizedStringKey {
        switch WorkoutSource.classify(row.source) {
        // "Imported" rather than naming the app: every string here is one the catalog already carries in
        // all nine locales, so the honesty fix ships translated on day one. A source-specific variant
        // ("Imported from Apple Health") would be a NEW key, and nothing catches a missing entry: the i18n
        // audit checks locale coverage OF catalog entries, not that a `String(localized:)` literal has one.
        // It would have read English on every non-English device while the gate stayed green.
        case .apple, .whoop, .lifting, .activityFile: return "Imported"
        case .detected, .manual: return "Recorded on device"
        }
    }

    private var routeDescription: String {
        switch WorkoutSource.classify(row.source) {
        // Same rule as the overline: both of these are existing catalog keys with all nine locales. The
        // imported line carries the privacy claim without the "recorded on your device" the original
        // string opens with, which is the part that was untrue for a route another app collected.
        case .apple, .whoop, .lifting, .activityFile:
            return String(localized: "This stays on your device. It is never uploaded, never synced, never shared.")
        case .detected, .manual:
            return String(localized: "Your GPS route for this session, recorded and stored on your device. Nothing leaves your phone.")
        }
    }

    // MARK: - HR curve

    @ViewBuilder private var hrCurveCard: some View {
        if hrPoints.count > 1 {
            let values = hrPoints.map(\.value)
            let lo = max(0, (values.min() ?? 60) - 8)
            let hi = (values.max() ?? 180) + 8
            VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                ChartCard(
                    title: "HEART RATE",
                    subtitle: String(localized: "Beats per minute across the session"),
                    trailing: row.avgHr.map { String(localized: "avg \($0)") },
                    tint: StrandPalette.effortColor
                ) {
                    TrendChart(
                        points: hrPoints,
                        gradient: StrandPalette.effortGradient,
                        valueRange: lo...hi,
                        showsArea: true,
                        valueFormat: { String(localized: "\(Int($0.rounded())) bpm") },
                        dateFormat: { Self.tooltipTime.string(from: $0) },
                        accessibilityLabel: String(localized: "Heart rate during \(WorkoutSource.displaySport(row.sport))"),
                        workoutTimeAxis: Date(timeIntervalSince1970: TimeInterval(row.startTs))...Date(timeIntervalSince1970: TimeInterval(row.endTs))
                    )
                } footer: {
                    ChartFooter([
                        ("Avg", row.avgHr.map { String(localized: "\($0) bpm") } ?? "–"),
                        ("Peak", row.maxHr.map { String(localized: "\($0) bpm") } ?? String(localized: "\(Int((values.max() ?? 0).rounded())) bpm")),
                        ("Low", String(localized: "\(Int((values.min() ?? 0).rounded())) bpm")),
                    ])
                }
                // #18: the row's Avg HR can be EDITED on the manual sheet while the graph, zones and Effort
                // stay from the recorded session (preservingCaptured keeps the captured strain/zones). When
                // the typed average disagrees materially with this trace's own mean AND the row carries that
                // captured strain/zones, say so plainly. We do NOT re-score from the typed number.
                if avgHrEditedDisclosure(traceMean: values.reduce(0, +) / Double(values.count)) {
                    Text("The average above was edited. The graph, zones and Effort stay from the recorded session.")
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } else if loaded {
            NoopCard {
                emptyNote("No heart-rate samples were recorded over this session's window.")
            }
        }
    }

    /// #18: whether the displayed Avg HR was edited away from what this HR trace implies. True only when the
    /// row carries CAPTURED strain or zones (so the graph/zones/Effort are from a real recording, not the
    /// typed value) AND the row's avgHr differs from the trace mean by more than a small tolerance. The
    /// tolerance absorbs ordinary rounding/bucketing drift so an unedited session never trips the note.
    private func avgHrEditedDisclosure(traceMean: Double) -> Bool {
        guard let avg = row.avgHr, row.strain != nil || row.zonesJSON != nil else { return false }
        return abs(Double(avg) - traceMean) > 3
    }

    // MARK: - HR zones

    @ViewBuilder private var zonesCard: some View {
        if let z = zoneMinutes, z.reduce(0, +) > 0 {
            let total = z.reduce(0, +)
            let busiest = z.indices.max(by: { z[$0] < z[$1] }) ?? 0
            VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                SectionHeader("HR Zones",
                              overline: zonesFromImport ? "Whoop import" : "From strap HR",
                              trailing: String(localized: "\(Int(total.rounded()))m in zone"))
                NoopCard(tint: StrandPalette.effortColor) {
                    VStack(alignment: .leading, spacing: 12) {
                        GeometryReader { geo in
                            HStack(spacing: 2) {
                                ForEach(0..<5, id: \.self) { i in
                                    Rectangle()
                                        .fill(StrandPalette.hrZoneColor(i + 1))
                                        .frame(width: max(0, CGFloat(z[i] / total) * geo.size.width))
                                        .overlay {
                                            if i == busiest {
                                                Rectangle()
                                                    .strokeBorder(StrandPalette.textPrimary.opacity(0.85), lineWidth: 1.5)
                                            }
                                        }
                                }
                            }
                        }
                        .frame(height: 34)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(String(localized: "Heart-rate zone split: \((1...5).map { String(localized: "zone \($0) \(Int((z[$0 - 1] / total * 100).rounded())) percent") }.joined(separator: ", "))"))
                        Divider().overlay(StrandPalette.hairline)
                        HStack(spacing: 0) {
                            ForEach(0..<5, id: \.self) { i in
                                zoneStat(i + 1, minutes: z[i], total: total)
                            }
                        }
                        Text(zonesFromImport
                             ? "WHOOP's imported per-zone split for this session."
                             : "Time in each %HRmax zone, derived from the strap's heart rate over this window (approximate).")
                            .font(StrandFont.footnote)
                            .foregroundStyle(StrandPalette.textTertiary)
                    }
                }
            }
        }
    }

    private func zoneStat(_ zone: Int, minutes: Double, total: Double) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(StrandPalette.hrZoneColor(zone))
                    .frame(width: 9, height: 9)
                Text("Z\(zone)" as String).strandOverline()
            }
            Text("\(Int((minutes / max(total, 0.001) * 100).rounded()))%")
                .font(StrandFont.number(15))
                .foregroundStyle(StrandPalette.textPrimary)
            Text(durationLabel(minutes * 60))
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.textTertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Effort contribution

    private func effortCard(strain: Double) -> some View {
        // The session's Effort as the signature liquid gauge: a `LiquidVessel` tinted Effort, filled to the
        // session's contribution on the user's selected scale, with the value counting up over it — the
        // same hero language as the Workouts list's Typical Effort gauge and the Sleep Rest hero. The
        // explanatory sentence keeps its place beside the gauge.
        let displayValue = UnitFormatter.effortValue(strain, scale: effortScale)
        let scaleMax: Double = effortScale == .whoop ? 21 : 100
        let fraction = max(0, min(1, displayValue / scaleMax))
        return VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            SectionHeader("Effort", overline: "This session")
            NoopCard(tint: StrandPalette.effortColor) {
                HStack(alignment: .center, spacing: 18) {
                    ZStack {
                        // Static (posed) vessel — a compact liquid gauge inside a card, so it costs a single
                        // cached frame rather than a live canvas (same call as Trends' pip vessels).
                        LiquidVessel(value: fraction, tint: StrandPalette.effortColor, animated: false)
                            .frame(width: 88, height: 88)
                        VStack(spacing: 0) {
                            // The session's Effort contribution ticks up to its value — the NOOP signature.
                            CountUpText(value: displayValue,
                                        format: { String(format: "%.1f", $0) },
                                        font: StrandFont.rounded(28),
                                        color: StrandPalette.textPrimary)
                                .shadow(color: .black.opacity(0.5), radius: 5, y: 1)
                            Text(effortScale == .whoop ? "of 21" : "of 100")
                                .font(StrandFont.caption)
                                .foregroundStyle(StrandPalette.textSecondary)
                        }
                        .allowsHitTesting(false)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(String(localized: "Effort \(UnitFormatter.effortDisplay(strain, scale: effortScale)) \(effortScale == .whoop ? "of 21" : "of 100")"))
                    Spacer(minLength: 0)
                    Text("This session's contribution to the day's Effort, as captured during the workout.")
                        .font(StrandFont.subhead)
                        .foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 240, alignment: .leading)
                }
            }
        }
    }

    // MARK: - Bits

    private func emptyNote(_ text: String) -> some View {
        Text(text)
            .font(StrandFont.subhead)
            .foregroundStyle(StrandPalette.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// `automatic`: a row NOOP added by itself (stored as manual), badged as in the Workouts list.
    private func sourceBadge(_ source: String, automatic: Bool) -> some View {
        let (label, tint): (String, Color) = {
            if automatic { return (String(localized: "Auto"), StrandPalette.metricPurple) }
            switch WorkoutSource.classify(source) {
            case .whoop:    return (String(localized: "Whoop"), StrandPalette.accent)
            case .apple:    return (String(localized: "Apple"), StrandPalette.metricCyan)
            case .detected: return (String(localized: "Detected"), StrandPalette.metricPurple)
            case .manual:   return (String(localized: "Manual"), StrandPalette.statusWarning)
            case .lifting:  return (String(localized: "Lifting"), StrandPalette.zone2)
            case .activityFile: return (String(localized: "File"), StrandPalette.metricAmber)
            }
        }()
        return SourceBadge("\(label)", tint: tint)
    }

    // MARK: - Formatting (kept local, matching WorkoutsView's rhythm)

    private static let dateFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = .autoupdatingCurrent
        f.dateFormat = "EEEE d MMM yyyy"
        return f
    }()
    /// #1821: routed through AppClock so the Clock format setting reaches this label. Was a `static
    /// let`, which would have frozen the reader's choice at first use until the app relaunched.
    private static var timeFmt: DateFormatter { AppClock.hourMinuteFormatter() }
    /// #1821: routed through AppClock so the Clock format setting reaches this label. Was a `static
    /// let`, which would have frozen the reader's choice at first use until the app relaunched.
    private static var tooltipTime: DateFormatter { AppClock.hourMinuteFormatter() }

    private func dateLabel(_ ts: Int) -> String {
        Self.dateFmt.string(from: Date(timeIntervalSince1970: TimeInterval(ts)))
    }
    private func timeLabel(_ ts: Int) -> String {
        Self.timeFmt.string(from: Date(timeIntervalSince1970: TimeInterval(ts)))
    }
    private func timeRangeLabel(_ start: Int, _ end: Int) -> String {
        end > start ? "\(timeLabel(start))-\(timeLabel(end))" : timeLabel(start)
    }
    private func durationLabel(_ s: Double?) -> String {
        guard let s, s > 0 else { return "–" }
        let total = Int(s.rounded())
        let h = total / 3600, m = (total % 3600) / 60
        if h > 0 { return String(localized: "\(h)h \(m)m") }
        return String(localized: "\(m)m")
    }
    private func distanceLabel(_ m: Double?) -> String {
        guard let m, m > 0 else { return "–" }
        return UnitFormatter.distanceFromMeters(m, system: distanceUnitSystem)
    }
    private func grouped(_ v: Double) -> String {
        Self.intFmt.string(from: NSNumber(value: Int(v.rounded()))) ?? "\(Int(v.rounded()))"
    }
    private static let intFmt: NumberFormatter = {
        let f = NumberFormatter(); f.numberStyle = .decimal; f.maximumFractionDigits = 0; return f
    }()
}

// MARK: - Route map (#524)
//
// A MapKit map of the captured route polyline, drawn with start (green) + end (red) markers — the Apple
// analogue of Android's `RouteCanvas`, but on real map tiles. Built as a platform-bridged representable
// around `MKMapView` so it runs on BOTH iOS 17 and macOS 13 (SwiftUI's newer `Map { MapPolyline }` needs
// iOS 17 / macOS 14, and the macOS deployment target is 13). The map is offline-capable: MapKit caches
// tiles locally and the route itself is on-device — NOOP never sends the route anywhere.

#if canImport(MapKit) && canImport(UIKit)
import UIKit
typealias RouteMapRepresentable = UIViewRepresentable
#elseif canImport(MapKit) && canImport(AppKit)
import AppKit
typealias RouteMapRepresentable = NSViewRepresentable
#endif

#if canImport(MapKit)
struct WorkoutRouteMap: RouteMapRepresentable {
    let points: [RouteMath.LatLng]

    private var coordinates: [CLLocationCoordinate2D] {
        points.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    private func makeMap(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        map.showsUserLocation = false
        configure(map)
        return map
    }

    /// Draw the polyline + start/end pins and frame the route. Replaces any existing overlays so a
    /// re-render doesn't stack them.
    private func configure(_ map: MKMapView) {
        map.removeOverlays(map.overlays)
        map.removeAnnotations(map.annotations)
        let coords = coordinates
        guard coords.count >= 2 else { return }
        let line = MKPolyline(coordinates: coords, count: coords.count)
        map.addOverlay(line)

        let start = MKPointAnnotation(); start.coordinate = coords.first!; start.title = String(localized: "Start")
        let end = MKPointAnnotation(); end.coordinate = coords.last!; end.title = String(localized: "Finish")
        map.addAnnotations([start, end])

        // Frame the whole route with a little padding so the line isn't flush to the edges.
        let rect = line.boundingMapRect
        let inset = UIEdgeInsetsLikePadding
        map.setVisibleMapRect(rect, edgePadding: inset, animated: false)
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let line = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
            let r = MKPolylineRenderer(polyline: line)
            // Effort-amber world, matching the rest of the workout detail. A platform colour (the
            // renderer needs a UIColor/NSColor, not a SwiftUI Color); kept close to the Effort accent.
            r.strokeColor = RoutePlatformColor.effort
            r.lineWidth = 4
            r.lineJoin = .round
            r.lineCap = .round
            return r
        }
    }

    #if canImport(UIKit)
    private var UIEdgeInsetsLikePadding: UIEdgeInsets { UIEdgeInsets(top: 24, left: 24, bottom: 24, right: 24) }
    func makeUIView(context: Context) -> MKMapView { makeMap(context: context) }
    func updateUIView(_ map: MKMapView, context: Context) { configure(map) }
    #elseif canImport(AppKit)
    private var UIEdgeInsetsLikePadding: NSEdgeInsets { NSEdgeInsets(top: 24, left: 24, bottom: 24, right: 24) }
    func makeNSView(context: Context) -> MKMapView { makeMap(context: context) }
    func updateNSView(_ map: MKMapView, context: Context) { configure(map) }
    #endif
}

/// The route stroke colour as a platform colour (MapKit's renderer can't take a SwiftUI `Color`). A fixed
/// Effort-amber so it reads in the same colour world as the rest of the screen on both platforms.
private enum RoutePlatformColor {
    #if canImport(UIKit)
    static let effort = UIColor(red: 0.98, green: 0.62, blue: 0.16, alpha: 1.0)
    #elseif canImport(AppKit)
    static let effort = NSColor(red: 0.98, green: 0.62, blue: 0.16, alpha: 1.0)
    #endif
}
#else
/// Platforms without MapKit (none we ship, but keeps the type resolvable): no route map.
struct WorkoutRouteMap: View {
    let points: [RouteMath.LatLng]
    var body: some View { Color.clear }
}
#endif

#if DEBUG
#Preview("Workout Detail") {
    NavigationStack {
        WorkoutDetailView(row: WorkoutRow(
            startTs: Int(Date().timeIntervalSince1970) - 3600,
            endTs: Int(Date().timeIntervalSince1970),
            sport: "Running", source: "whoop", durationS: 3600, energyKcal: 712,
            avgHr: 152, maxHr: 178, strain: 14.2, distanceM: 10_400,
            zonesJSON: #"{"z1":12.5,"z2":28.0,"z3":33.5,"z4":18.0,"z5":6.0}"#, notes: nil, steps: nil))
            .environmentObject(Repository(deviceId: "preview"))
    }
    .frame(width: 1040, height: 940)
    .preferredColorScheme(.dark)
}
#endif
