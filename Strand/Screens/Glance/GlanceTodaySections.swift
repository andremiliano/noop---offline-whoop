import SwiftUI
import StrandDesign
import StrandAnalytics
import WhoopStore

// The sections of the Glance Today (#2463). Each takes the figures Today has already resolved, or reads
// them through the same resolver another screen uses (`BodyVitalSigns` for the Health Monitor, the Stress
// tab's own day curve), so a Glance section and the screen it opens cannot disagree.

// MARK: - Score card

/// One fact in the score card's plan row: what to aim for, as a label and a value.
struct GlancePlanItem: Identifiable {
    let icon: String
    let tint: Color
    let label: String
    let value: String
    var id: String { label }
}

/// The three rings, with the day's synthesis and Effort target beneath them in the same card.
struct GlanceScoreCard<Rings: View>: View {
    let synthesis: String
    /// A second line under the synthesis — the calibration reason or the calm-day Effort note — or nil.
    let note: String?
    /// The day's plan (Effort to aim for, tonight's sleep), empty for none.
    let plan: [GlancePlanItem]
    let effort: Double?
    let band: ClosedRange<Double>?
    let scale: EffortScale
    /// The target applies to today only; a past day shows the synthesis alone.
    let showsTarget: Bool
    let cardOpacity: Double
    @ViewBuilder let rings: () -> Rings

    private var decimals: Int { scale == .whoop ? 1 : 0 }

    var body: some View {
        VStack(spacing: 0) {
            rings()
                .padding(.vertical, NoopMetrics.space4)
                .padding(.horizontal, NoopMetrics.space3)
            Rectangle().fill(StrandPalette.hairline).frame(height: 1)
            VStack(alignment: .leading, spacing: NoopMetrics.space2) {
                Text("Synthesis").strandOverline()
                Text(verbatim: synthesis)
                    .font(StrandFont.body)
                    .foregroundStyle(StrandPalette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let note {
                    Text(verbatim: note)
                        .font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !plan.isEmpty {
                    HStack(spacing: NoopMetrics.space2) {
                        ForEach(plan) { item in
                            HStack(spacing: NoopMetrics.space2) {
                                Image(systemName: item.icon)
                                    .font(StrandFont.subhead)
                                    .foregroundStyle(item.tint)
                                    .frame(width: 18)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(verbatim: item.label)
                                        .font(StrandFont.caption)
                                        .foregroundStyle(StrandPalette.textSecondary)
                                    Text(verbatim: item.value)
                                        .font(StrandFont.number(17))
                                        .foregroundStyle(StrandPalette.textPrimary)
                                }
                                .lineLimit(1).minimumScaleFactor(0.75)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, NoopMetrics.space3)
                            .padding(.vertical, NoopMetrics.space2)
                            .frame(maxWidth: .infinity)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(StrandPalette.surfaceInset.opacity(0.6)))
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(.top, NoopMetrics.space1)
                }
                if showsTarget {
                    NavigationLink(value: GlanceScoreRoute.effort) {
                        VStack(alignment: .leading, spacing: NoopMetrics.space2) {
                            // The range itself is in the plan row above; stating it here too would be
                            // the same fact twice.
                            EffortTargetBar(axisMax: EffortTarget.axisMax(scale), band: band, effort: effort)
                            EffortTargetStatusText(standing: EffortTarget.standing(effort: effort, band: band),
                                                   hasBand: band != nil, decimals: decimals)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityHint(Text("Opens the trend and readings"))
                    .padding(.top, NoopMetrics.space2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(NoopMetrics.cardPadding)
        }
        .background(NoopPanelSurface(cornerRadius: 26, elevated: true, surfaceOpacity: cardOpacity))
    }
}

// MARK: - Stress

/// Today's stress through the waking hours: the Stress tab's own line, with its highest, lowest and
/// average hour. Opens the Stress tab.
struct GlanceStressCard: View {
    let hours: [DaytimeStress.HourPoint]
    /// The day's curve is still being scored: the card holds the height it will have, so nothing below moves.
    var loading = false
    /// The nightly score the Stress page opens with, shown while today's own line is still empty.
    var nightlyScore: Double? = nil

    var body: some View {
        NavigationLink(value: TabRoute.stress) {
            VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                HStack {
                    Text("Stress through the day")
                        .font(StrandFont.headline)
                        .foregroundStyle(StrandPalette.textPrimary)
                    Spacer()
                    GlanceChevron()
                }
                let levels = hours.compactMap(\.level)
                if loading {
                    Color.clear.frame(height: 131)
                } else if levels.isEmpty {
                    // The honest blank: only waking hours score and an hour needs enough heart rate, so
                    // early morning is empty by construction rather than by failure.
                    // "Calibrating" here read as a fault beside a Stress page that had a score.
                    VStack(alignment: .leading, spacing: NoopMetrics.space2) {
                        if let nightlyScore { stat(String(localized: "Latest night"), nightlyScore) }
                        Text("Today's line fills in between 06:00 and 22:00.")
                            .font(StrandFont.caption)
                            .foregroundStyle(StrandPalette.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                } else {
                    DaytimeLoadLine(hours: hours)
                    HStack(spacing: 0) {
                        stat(String(localized: "Highest"), levels.max())
                        stat(String(localized: "Lowest"), levels.min())
                        stat(String(localized: "Average"), levels.reduce(0, +) / Double(levels.count))
                    }
                }
            }
            .padding(NoopMetrics.cardPadding)
            .background(NoopPanelSurface(cornerRadius: NoopMetrics.cardRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(LiquidPressStyle())
    }

    private func stat(_ label: String, _ v: Double?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: v.map { String(format: "%.1f", locale: AppLanguage.activeLocale, $0) } ?? "—")
                .font(StrandFont.number(20))
                .foregroundStyle(StrandPalette.textPrimary)
            Text(verbatim: label).font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Health Monitor

/// One Health Monitor tile: the vital, its value, what that means in plain words, and a small gauge with
/// the normal range shaded and today marked in it.
struct GlanceMonitorTile: View {
    let icon: String
    let label: String
    let value: String?
    let status: GlanceStatus
    /// The gauge's marker and shaded normal range, each 0 (bottom) … 1 (top), or nil without a trend.
    let gauge: Gauge?
    let tint: Color

    struct Gauge: Equatable {
        let marker: Double
        let band: ClosedRange<Double>?
    }

    var body: some View {
        HStack(alignment: .top, spacing: NoopMetrics.space2) {
            VStack(alignment: .leading, spacing: NoopMetrics.space2) {
                Label {
                    Text(verbatim: label).font(StrandFont.subhead)
                } icon: {
                    Image(systemName: icon)
                }
                .foregroundStyle(StrandPalette.textSecondary)
                .lineLimit(2).minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: value ?? String(localized: "No data"))
                    .font(StrandFont.number(value == nil ? 20 : 24))
                    .foregroundStyle(value == nil ? StrandPalette.textTertiary : StrandPalette.textPrimary)
                    .lineLimit(1).minimumScaleFactor(0.55)
                Label {
                    Text(verbatim: status.text).font(StrandFont.caption.weight(.medium))
                } icon: {
                    Image(systemName: status.icon)
                }
                .foregroundStyle(status.color)
                .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            GeometryReader { geo in
                let h = geo.size.height
                ZStack(alignment: .bottom) {
                    Capsule().fill(StrandPalette.surfaceInset)
                    if let band = gauge?.band {
                        Capsule()
                            .fill(StrandPalette.statusPositive.opacity(0.35))
                            .frame(height: max(6, CGFloat(band.upperBound - band.lowerBound) * h))
                            .offset(y: -CGFloat(band.lowerBound) * h)
                    }
                    if let marker = gauge?.marker {
                        Circle()
                            .strokeBorder(tint, lineWidth: 2.5)
                            .background(Circle().fill(StrandPalette.surfaceBase))
                            .frame(width: 12, height: 12)
                            .offset(y: -CGFloat(max(0, min(1, marker))) * (h - 12))
                    }
                }
            }
            .frame(width: 12)
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
        .padding(NoopMetrics.space4)
        .background(NoopPanelSurface(cornerRadius: NoopMetrics.cardRadius))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// `value` and `range` placed on one axis spanning the recent `values`, the value and the range, so
    /// the marker sits inside the shaded band exactly when the value is inside the range.
    static func gauge(value: Double?, values: [Double], range: ClosedRange<Double>?) -> Gauge? {
        guard let value else { return nil }
        var all = values + [value]
        if let range { all += [range.lowerBound, range.upperBound] }
        guard let lo = all.min(), let hi = all.max(), hi > lo else { return nil }
        let f = { (x: Double) in (x - lo) / (hi - lo) }
        return Gauge(marker: f(value), band: range.map { f($0.lowerBound)...f($0.upperBound) })
    }
}

/// The vitals grid: every vital the Health tab resolves that has a value, in plain words, plus last
/// night's sleep. Each tile opens its own plain-language page.
struct GlanceHealthMonitor: View {
    @EnvironmentObject private var repo: Repository
    /// Last night's time asleep, from the day row the Rest ring reads.
    let sleepMinutes: Double?
    let dayKey: String
    /// Today's steps as Today's own Steps tile resolves them (imported first), and that tile's metric page.
    let steps: Double?
    let stepsRoute: TabRoute
    /// Minutes worn so far today, nil until read.
    var wornMinutes: Int? = nil

    @State private var allReadings: [BodyVitalReading] = []
    /// VO₂ max: NOOP's own estimate, or Apple Health's value when there is none. Nil hides
    /// the tile: it is a slow fitness figure, not an overnight vital, so it has no "No data" state here.
    @State private var vo2: GlanceVO2?
    @EnvironmentObject private var profile: ProfileStore
    private let units = GlanceUnitPrefs()

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space2) {
            if !true, let wornMinutes { GlanceWearLine(minutes: wornMinutes, ofSoFar: false) }
            grid
            if true, let wornMinutes { GlanceWearLine(minutes: wornMinutes, ofSoFar: true) }
        }
    }

    @ViewBuilder private var grid: some View {
        let readings = allReadings.filter(GlanceVitalInputs.showsOnGlance)
        LazyVGrid(columns: [GridItem(.flexible(), spacing: NoopMetrics.gap),
                            GridItem(.flexible(), spacing: NoopMetrics.gap)],
                  spacing: NoopMetrics.gap) {
            ForEach(readings) { r in
                NavigationLink(value: GlanceScoreRoute.vital(r.key)) {
                    GlanceMonitorTile(icon: GlanceVitalInputs.icon(r.key), label: r.label, value: r.formattedValue,
                                      status: .vital(r),
                                      gauge: GlanceMonitorTile.gauge(value: r.value, values: r.sparkline ?? [], range: r.normalRange),
                                      tint: r.metricColor)
                }
                .buttonStyle(LiquidPressStyle())
            }
            let sleep = GlanceHistory.trend(days: repo.days, through: dayKey, value: sleepMinutes, \.totalSleepMin)
            NavigationLink(value: GlanceScoreRoute.rest) {
                GlanceMonitorTile(icon: "bed.double.fill", label: String(localized: "Sleep"),
                                  value: sleepMinutes.map { GlanceDuration.text(minutes: $0) },
                                  status: .usual(sleep.result),
                                  gauge: GlanceMonitorTile.gauge(value: sleepMinutes, values: sleep.values, range: sleep.result.band),
                                  tint: StrandPalette.restLine)
            }
            .buttonStyle(LiquidPressStyle())
            if let vo2 {
                let norms = GlanceVO2.zones(age: profile.age, sex: profile.sex)
                NavigationLink {
                    GlanceTrendDetailPage(series: GlanceTrendSeries(
                        title: vo2.title, icon: "lungs.fill", tint: StrandPalette.chargeColor,
                        points: vo2.points, format: { GlanceVO2.text($0) },
                        detailsRoute: .metric(vo2.metricKey),
                        zones: norms?.zones ?? [], zoneNote: [vo2.note, norms?.note].compactMap { $0 }.joined(separator: "\n\n")))
                } label: {
                    let trend = GlanceHistory.trend(vo2.points, through: "9999-99-99", value: nil)
                    GlanceMonitorTile(icon: "lungs.fill", label: vo2.title,
                                      value: GlanceVO2.text(vo2.latest),
                                      status: GlanceVO2.categoryName(vo2.latest, age: profile.age, sex: profile.sex)
                                          .map { name in GlanceStatus(text: String(localized: "\(name) for your age"), icon: "lungs.fill", tone: .info) }
                                          ?? vo2.status,
                                      gauge: GlanceMonitorTile.gauge(value: vo2.latest, values: trend.values,
                                                                     range: vo2.range),
                                      tint: StrandPalette.chargeColor)
                }
                .buttonStyle(LiquidPressStyle())
            }
            if let steps, steps > 0 { stepsTile(steps) }
        }
        .task(id: GlanceVitalInputs.reloadKey(repo, units: units)) {
            allReadings = await GlanceVitalInputs.loadReadings(repo, units: units)
            vo2 = await GlanceVO2.load(repo)
        }
    }
}

extension GlanceHealthMonitor {
    /// Today's steps. The status states the wearer's usual day and judges nothing: a day in progress
    /// compared with finished days would read "lower than usual" until evening.
    @ViewBuilder fileprivate func stepsTile(_ steps: Double) -> some View {
        let history = repo.days.filter { $0.day < dayKey }.suffix(14).compactMap { $0.steps }
            .map(Double.init).filter { $0 > 0 }
        let usual = history.isEmpty ? nil : UsualRange.percentile(history.sorted(), 0.5)
        let points = GlanceHistory.points(days: repo.days, through: dayKey) { $0.steps.map(Double.init) }
        NavigationLink {
            GlanceTrendDetailPage(series: GlanceTrendSeries(
                title: String(localized: "Steps"), icon: "figure.walk", tint: StrandPalette.chargeColor,
                points: points, format: { GlanceVO2.count($0) }, detailsRoute: stepsRoute))
        } label: {
            GlanceMonitorTile(icon: "figure.walk", label: String(localized: "Steps"),
                              value: GlanceVO2.count(steps),
                              status: usual.map { GlanceStatus(text: String(localized: "Typical day: \(GlanceVO2.count($0))"),
                                                               icon: "figure.walk", tone: .muted) }
                                  ?? GlanceStatus(text: String(localized: "Building your range"),
                                                  icon: "clock.fill", tone: .muted),
                              gauge: GlanceMonitorTile.gauge(value: steps, values: history,
                                                             range: UsualRange.band(history)),
                              tint: StrandPalette.chargeColor)
        }
        .buttonStyle(LiquidPressStyle())
    }
}

// MARK: - Timeline

/// The day in order: its workouts and the night that ended it, each with its score.
struct GlanceTimeline: View {
    /// The day's workouts, newest first — the list Today shows.
    let workouts: [WorkoutRow]
    let scale: EffortScale
    let night: CachedSleepSession?
    let restScore: Double?

    var body: some View {
        VStack(spacing: NoopMetrics.gap) {
            ForEach(workouts, id: \.startTs) { w in
                GlanceWorkoutTimelineRow(workout: w, scale: scale)
            }
            if let night {
                NavigationLink(value: GlanceScoreRoute.rest) {
                    GlanceTimelineRow(glyph: .sleep, badge: GlanceFormat.whole(restScore),
                                      tint: StrandPalette.restLine, title: String(localized: "Sleep"),
                                      subtitle: "\(GlanceFormat.time(night.startTs)) – \(GlanceFormat.time(night.endTs))")
                }
                .buttonStyle(LiquidPressStyle())
            }
            if workouts.isEmpty && night == nil {
                Text("No workouts or sleep recorded.")
                    .font(StrandFont.subhead)
                    .foregroundStyle(StrandPalette.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(NoopMetrics.cardPadding)
                    .background(NoopPanelSurface(cornerRadius: NoopMetrics.cardRadius))
            }
        }
    }
}

/// A past day's totals on Glance: its steps and calories, each against the days before it. The live
/// Health Monitor describes now, so a chosen day gets this instead.
struct GlanceDayTotals: View {
    @EnvironmentObject private var repo: Repository
    let dayKey: String
    let steps: Double?
    let stepsRoute: TabRoute
    let calories: Double?
    /// True for the strap's whole-day total, false for Apple Health's active energy.
    let caloriesAreTotal: Bool
    var wornMinutes: Int? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space2) {
            // The line keeps its place while it loads, so the tiles under it do not drop.
            GlanceWearLine(minutes: wornMinutes ?? 0, ofSoFar: false)
                .opacity(wornMinutes == nil ? 0 : 1)
                .accessibilityHidden(wornMinutes == nil)
            grid
        }
    }

    @ViewBuilder private var grid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: NoopMetrics.gap),
                            GridItem(.flexible(), spacing: NoopMetrics.gap)],
                  spacing: NoopMetrics.gap) {
            let stepHistory = repo.days.filter { $0.day < dayKey }.suffix(14).compactMap { $0.steps }
                .map(Double.init).filter { $0 > 0 }
            NavigationLink(value: stepsRoute) {
                GlanceMonitorTile(icon: "figure.walk", label: String(localized: "Steps"),
                                  value: steps.map { GlanceVO2.count($0) },
                                  status: Self.typical(stepHistory, icon: "figure.walk"),
                                  gauge: GlanceMonitorTile.gauge(value: steps, values: stepHistory,
                                                                 range: UsualRange.band(stepHistory)),
                                  tint: StrandPalette.chargeColor)
            }
            .buttonStyle(LiquidPressStyle())
            GlanceMonitorTile(icon: "flame.fill", label: String(localized: "Calories"),
                              value: calories.map { "\(GlanceVO2.count($0)) kcal" },
                              status: GlanceStatus(text: caloriesAreTotal ? String(localized: "Resting and active")
                                                   : String(localized: "Active energy"), icon: "flame.fill", tone: .muted),
                              gauge: nil, tint: StrandPalette.metricAmber)
        }
    }

    private static func typical(_ history: [Double], icon: String) -> GlanceStatus {
        guard !history.isEmpty else {
            return GlanceStatus(text: String(localized: "Building your range"), icon: "clock.fill", tone: .muted)
        }
        let usual = UsualRange.percentile(history.sorted(), 0.5)
        return GlanceStatus(text: String(localized: "Typical day: \(GlanceVO2.count(usual))"), icon: icon, tone: .muted)
    }
}

/// Wear time: minutes with a heart-rate reading, the strap's own sign it was on the wrist. A short day
/// explains a low step count or a score that could not be made.
struct GlanceWearLine: View {
    let minutes: Int
    /// Today counts against the day so far; a past day against its 24 hours.
    let ofSoFar: Bool

    var body: some View {
        let dayMinutes = ofSoFar
            ? max(1, Int(Date().timeIntervalSince(Calendar.current.startOfDay(for: Date())) / 60))
            : 1_440
        let share = Int((min(1, Double(minutes) / Double(dayMinutes)) * 100).rounded())
        HStack(spacing: NoopMetrics.space1) {
            Image(systemName: "applewatch.side.right")
            Text("Wear time")
            Text(verbatim: GlanceDuration.text(minutes: Double(minutes)))
                .foregroundStyle(share >= 80 ? StrandPalette.textPrimary : StrandPalette.statusWarning)
            Text(verbatim: "·")
            Text(ofSoFar ? "\(share)% of today so far" : "\(share)% of the day")
        }
        .font(StrandFont.caption)
        .foregroundStyle(StrandPalette.textSecondary)
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .padding(.horizontal, NoopMetrics.space1)
        .accessibilityElement(children: .combine)
    }
}

/// Is data actually arriving? The link (live, connected or not), how long since the strap last sent
/// anything, and how fresh the newest saved heart rate is. A connection alone does not prove either.
/// Its own leaf, so the live state it watches redraws this row and not Today. Tap for Devices.
struct GlanceLinkStatus: View {
    @EnvironmentObject private var live: LiveState
    @EnvironmentObject private var router: NavRouter
    let newestSavedTs: Int?

    var body: some View {
        Button { router.openDevices() } label: {
            // Five-second cadence: enough for "seconds ago" without redrawing on every frame.
            TimelineView(.periodic(from: .now, by: 5)) { context in
                let now = Int(context.date.timeIntervalSince1970)
                HStack(spacing: NoopMetrics.space2) {
                    Circle().fill(dotColor).frame(width: 8, height: 8)
                    Text(verbatim: line(now: now))
                        .font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textTertiary)
                }
                .padding(.horizontal, NoopMetrics.space3)
                .padding(.vertical, NoopMetrics.space2)
                .background(Capsule().fill(StrandPalette.surfaceInset.opacity(0.6)))
            }
        }
        .buttonStyle(LiquidPressStyle())
        .accessibilityHint(Text("Opens Devices"))
    }

    private var isLive: Bool { live.connected && live.heartRate != nil }

    private var dotColor: Color {
        isLive ? StrandPalette.statusPositive : live.connected ? StrandPalette.statusWarning : StrandPalette.textTertiary
    }

    private func line(now: Int) -> String {
        var parts = [isLive ? String(localized: "Live") : live.connected ? String(localized: "Connected")
                                                                           : String(localized: "Not connected")]
        if live.connected, let frame = live.lastFrameAtUnix {
            parts.append(String(localized: "strap \(Self.ago(now - frame))"))
        }
        if let saved = newestSavedTs { parts.append(String(localized: "saved \(Self.ago(now - saved))")) }
        if let synced = live.lastSyncedAt { parts.append(String(localized: "synced \(Self.ago(now - Int(synced)))")) }
        return parts.joined(separator: " · ")
    }

    /// "now", "40 s ago", "12 min ago", "3 h ago", "2 d ago".
    static func ago(_ seconds: Int) -> String {
        let s = max(0, seconds)
        switch s {
        case ..<5: return String(localized: "now")
        case ..<60: return String(localized: "\(s) s ago")
        case ..<3_600: return String(localized: "\(s / 60) min ago")
        case ..<86_400: return String(localized: "\(s / 3_600) h ago")
        default: return String(localized: "\(s / 86_400) d ago")
        }
    }
}
