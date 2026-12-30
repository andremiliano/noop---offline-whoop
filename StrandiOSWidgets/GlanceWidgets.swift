import WidgetKit
import SwiftUI
import AppIntents
import StrandDesign

// Small, single-purpose widgets built on the same App Group snapshot as `NOOPWidget`:
//   • Score: one score (pick Charge, Effort or Rest) as a Lock Screen circle or a big ring on the Home Screen.
//   • Steps, Recovery and Last workout: one square each on the Home Screen.
//   • Body Age: the number on its globe (Home Screen), or on its own (Lock Screen).
//   • Sleep: last night and tonight's bedtime, as Today states them.
// Strings resolve against the EXTENSION's own catalogue (StrandiOSWidgets/Localizable.xcstrings), not the app's: a
// new one has to be added there too, or it renders English.

/// Formats minutes as "7h 32m" / "45m".
private func durationText(_ minutes: Int) -> String {
    minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
}

// MARK: - Shared pieces of the small Home Screen widgets

/// A small square: what it is, one large number, one picture of it, one line of context.
struct SmallCard<Visual: View>: View {
    let symbol: String
    let title: String
    /// Used where the full title does not fit.
    var shortTitle: String? = nil
    let tint: Color
    let hero: String?
    var unit: String? = nil
    var heroDimmed = false
    var support: String? = nil
    @ViewBuilder let visual: Visual

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            SmallHeader(symbol: symbol, title: title, shortTitle: shortTitle, tint: tint)
            SmallFigure(text: hero, unit: unit, dimmed: heroDimmed)
            visual
            Spacer(minLength: 0)
            if let support = support ?? (hero == nil ? String(localized: "No data") : nil) {
                Text(support)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(StrandPalette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct SmallHeader: View {
    let symbol: String
    let title: String
    var shortTitle: String? = nil
    let tint: Color

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(tint)
            if let shortTitle {
                ViewThatFits(in: .horizontal) { Text(title); Text(shortTitle) }
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(StrandPalette.textSecondary)
            } else {
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(StrandPalette.textSecondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

struct SmallFigure: View {
    let text: String?
    var unit: String? = nil
    var size: CGFloat = 40
    var dimmed = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(text ?? "–")
                .font(.system(size: size, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(text == nil ? StrandPalette.textTertiary
                                 : dimmed ? StrandPalette.textSecondary : StrandPalette.textPrimary)
                .minimumScaleFactor(0.5)
            if let unit, text != nil {
                Text(unit).font(.system(size: 14, weight: .semibold)).foregroundStyle(StrandPalette.textSecondary)
                    .minimumScaleFactor(0.7)
            }
        }
        .lineLimit(1)
    }
}

/// How full a value is. The track stays when there is no value, so nothing around it moves.
struct SmallBar: View {
    let fill: Double?
    let tint: Color
    var height: CGFloat = 7

    var body: some View {
        Capsule().fill(StrandPalette.textPrimary.opacity(0.12))
            .overlay(alignment: .leading) {
                if let fill {
                    GeometryReader { geo in
                        Capsule().fill(tint)
                            .frame(width: max(height, geo.size.width * min(1, max(0, fill))))
                            .widgetAccentable()
                    }
                }
            }
            .frame(height: height)
    }
}

/// One entry type for the static widgets here: the snapshot at a time.
struct GlanceEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct GlanceProvider: TimelineProvider {
    func placeholder(in context: Context) -> GlanceEntry { GlanceEntry(date: Date(), snapshot: .placeholder) }

    func getSnapshot(in context: Context, completion: @escaping (GlanceEntry) -> Void) {
        WidgetStyle.apply()
        let fallback: WidgetSnapshot = context.isPreview ? .placeholder : .unavailable
        completion(GlanceEntry(date: Date(), snapshot: WidgetSnapshot.load() ?? fallback))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<GlanceEntry>) -> Void) {
        WidgetStyle.apply()
        let next = Date().addingTimeInterval(30 * 60)   // the app also reloads whenever it publishes
        completion(Timeline(entries: [GlanceEntry(date: Date(), snapshot: WidgetSnapshot.load() ?? .unavailable)],
                            policy: .after(next)))
    }
}

// MARK: - Score (configurable)

enum ScoreKind: String, AppEnum {
    case charge, effort, rest

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Score" }
    static var caseDisplayRepresentations: [ScoreKind: DisplayRepresentation] {
        [.charge: "Charge", .effort: "Effort", .rest: "Rest"]
    }

    var symbol: String {
        switch self {
        case .charge: return "bolt.heart.fill"
        case .effort: return "flame.fill"
        case .rest: return "moon.fill"
        }
    }
}

struct ScoreWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "Score" }
    static var description: IntentDescription { IntentDescription("Choose which score to show.") }

    @Parameter(title: "Score", default: .charge)
    var kind: ScoreKind
}

struct ScoreEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    let kind: ScoreKind
}

struct ScoreProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ScoreEntry {
        ScoreEntry(date: Date(), snapshot: .placeholder, kind: .charge)
    }

    func snapshot(for configuration: ScoreWidgetIntent, in context: Context) async -> ScoreEntry {
        WidgetStyle.apply()
        let fallback: WidgetSnapshot = context.isPreview ? .placeholder : .unavailable
        return ScoreEntry(date: Date(), snapshot: WidgetSnapshot.load() ?? fallback, kind: configuration.kind)
    }

    func timeline(for configuration: ScoreWidgetIntent, in context: Context) async -> Timeline<ScoreEntry> {
        WidgetStyle.apply()
        let entry = ScoreEntry(date: Date(), snapshot: WidgetSnapshot.load() ?? .unavailable, kind: configuration.kind)
        return Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(30 * 60)))
    }
}

struct ScoreWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: ScoreEntry

    private var snap: WidgetSnapshot { entry.snapshot.asShown(at: entry.date) }

    /// (name, symbol, centre text, 0…1 fill, tint) for one score; nil fill when unscored.
    private func reading(_ kind: ScoreKind) -> (String, String, String?, Double?, Color) {
        scoreReading(kind, snap)
    }

    var body: some View {
        let (name, symbol, text, fill, tint) = reading(entry.kind)
        switch family {
        case .accessoryInline:
            Label("\(name) \(text ?? "–")", systemImage: symbol)
        case .systemSmall:
            VStack(spacing: 6) {
                ring(text: text, fill: fill, tint: tint)
                SmallHeader(symbol: symbol, title: name, tint: tint)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(name))
            .accessibilityValue(Text(text ?? String(localized: "No data")))
        default:
            Gauge(value: fill ?? 0, in: 0...1) {
                Image(systemName: symbol)
            } currentValueLabel: {
                Text(text ?? "–").font(.system(.title2, design: .rounded).weight(.bold)).monospacedDigit()
            }
            .gaugeStyle(.accessoryCircular)
            .tint(tint)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(name))
            .accessibilityValue(Text(text ?? String(localized: "No data")))
        }
    }

    /// Thinner in the WHOOP-like look, with "%" after Charge and Rest, as on Today's rings.
    private func ring(text: String?, fill: Double?, tint: Color) -> some View {
        let width: CGFloat = StrandPalette.isWhoop ? 8 : 11
        let suffix = StrandPalette.isWhoop && entry.kind != .effort && text != nil ? "%" : ""
        return ZStack {
            Circle().stroke(StrandPalette.textPrimary.opacity(0.12), lineWidth: width)
            if let fill {
                Circle()
                    .trim(from: 0, to: max(0.001, min(1, fill)))
                    .stroke(tint, style: StrokeStyle(lineWidth: width, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .widgetAccentable()
            }
            (Text(text ?? "–").font(.system(size: 38, weight: .bold, design: .rounded))
                + Text(verbatim: suffix).font(.system(size: 18, weight: .semibold, design: .rounded)))
                .monospacedDigit()
                .foregroundStyle(text == nil ? StrandPalette.textTertiary : StrandPalette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.horizontal, width + 2)
        }
        .padding(width / 2)
        .aspectRatio(1, contentMode: .fit)
    }
}

/// (name, symbol, centre text, 0…1 fill, tint) for one score; nil fill when unscored. Shared by the
/// single-score circle and the all-three circle so the two cannot read a score differently.
private func scoreReading(_ kind: ScoreKind, _ snap: WidgetSnapshot) -> (String, String, String?, Double?, Color) {
    switch kind {
    case .charge:
        let tint = snap.recovery.map { StrandPalette.isWhoop ? StrandPalette.recoveryColor(Double($0))
                                                             : StrandPalette.chargeColor } ?? StrandPalette.textTertiary
        return (String(localized: "Charge"), kind.symbol, snap.recovery.map(String.init),
                snap.recovery.map { Double($0) / 100 }, tint)
    case .effort:
        return (String(localized: "Effort"), kind.symbol, snap.effortDisplay ?? snap.effort.map(String.init),
                snap.effort.map { Double($0) / 100 }, StrandPalette.effortColor)
    case .rest:
        return (String(localized: "Rest"), kind.symbol, snap.rest.map(String.init), snap.rest.map { Double($0) / 100 },
                StrandPalette.restColor)
    }
}

struct ScoreWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "NOOPScoreWidget", intent: ScoreWidgetIntent.self, provider: ScoreProvider()) { entry in
            ScoreWidgetView(entry: entry)
                .containerBackground(StrandPalette.surfaceBase, for: .widget)
        }
        .configurationDisplayName("NOOP Score")
        .description("One score in a ring: Charge, Effort or Rest.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryInline])
    }
}

/// All three scores in ONE Lock Screen space: nested rings, outer to inner Charge · Effort · Rest, with the
/// Charge number in the middle. Three stacked numbers fitted only at 11 pt, which nobody could read.
struct AllScoresView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: GlanceEntry

    private var snap: WidgetSnapshot { entry.snapshot.asShown(at: entry.date) }

    var body: some View {
        let rows = [ScoreKind.charge, .effort, .rest].map { scoreReading($0, snap) }
        switch family {
        case .accessoryInline:
            Text(rows.map { "\($0.0) \($0.2 ?? "–")" }.joined(separator: " · "))
        default:
            ZStack {
                AccessoryWidgetBackground()
                ForEach(0..<3, id: \.self) { i in
                    let inset = CGFloat(i) * 6.5 + 3
                    Circle().stroke(.primary.opacity(0.18), lineWidth: 5).padding(inset)
                    Circle()
                        .trim(from: 0, to: max(0.001, min(1, rows[i].3 ?? 0)))
                        .stroke(renderingMode == .fullColor ? AnyShapeStyle(rows[i].4)
                                                            : AnyShapeStyle(.primary.opacity(1 - Double(i) * 0.25)),
                                style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(inset)
                }
                Text(rows[0].2 ?? "–")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 20)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Charge, Effort and Rest"))
            .accessibilityValue(Text(rows.map { "\($0.0) \($0.2 ?? "no data")" }.joined(separator: ", ")))
        }
    }
}

struct AllScoresWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NOOPAllScoresWidget", provider: GlanceProvider()) { entry in
            AllScoresView(entry: entry)
                .containerBackground(StrandPalette.surfaceBase, for: .widget)
        }
        .configurationDisplayName("NOOP Scores")
        .description("Charge, Effort and Rest as nested rings, with your Charge in the middle.")
        .supportedFamilies([.accessoryCircular, .accessoryInline])
    }
}

// MARK: - Body today

/// Steps so far and last night's HRV and resting heart rate, in the same large figures as the scores.
struct BodyTodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NOOPBodyTodayWidget", provider: GlanceProvider()) { entry in
            let snap = entry.snapshot.asShown(at: entry.date)
            HStack(alignment: .top, spacing: 8) {
                // Five digits need the room of the other two together.
                AccessoryFigure(label: String(localized: "Steps"), text: snap.steps.map { $0.formatted() })
                    .frame(width: 74)
                AccessoryFigure(label: "HRV", text: snap.hrv.map(String.init))
                AccessoryFigure(label: String(localized: "RHR"), text: snap.restingHr.map(String.init))
            }
            .containerBackground(StrandPalette.surfaceBase, for: .widget)
        }
        .configurationDisplayName("Steps and recovery")
        .description("Today's steps with last night's HRV and resting heart rate.")
        .supportedFamilies([.accessoryRectangular])
    }
}

// MARK: - Steps, Recovery, Last workout (small squares)

struct StepsWidgetView: View {
    let entry: GlanceEntry

    var body: some View {
        let snap = entry.snapshot.asShown(at: entry.date)
        let typical = snap.stepsTypical.map { String(localized: "Typical day: \($0.formatted())") }
        SmallCard(symbol: "figure.walk", title: String(localized: "Steps"), tint: StrandPalette.chargeColor,
                  hero: snap.steps.map { $0.formatted() }, support: typical) {
            // Full at the wearer's own typical day; there is no step goal in NOOP to fill towards.
            if let usual = snap.stepsTypical, usual > 0 {
                SmallBar(fill: snap.steps.map { Double($0) / Double(usual) }, tint: StrandPalette.chargeColor, height: 10)
                    .padding(.top, 6)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Steps"))
        .accessibilityValue(Text([snap.steps?.formatted() ?? String(localized: "No data"), typical].compactMap { $0 }
            .joined(separator: ", ")))
    }
}

struct StepsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NOOPStepsWidget", provider: GlanceProvider()) { entry in
            StepsWidgetView(entry: entry)
                .containerBackground(StrandPalette.surfaceBase, for: .widget)
        }
        .configurationDisplayName("Steps")
        .description("Today's steps against your typical day.")
        .supportedFamilies([.systemSmall])
    }
}

/// Last night's HRV and resting heart rate, each beside the normal Charge compares it with.
struct RecoveryWidgetView: View {
    let entry: GlanceEntry

    var body: some View {
        let snap = entry.snapshot.asShown(at: entry.date)
        VStack(alignment: .leading, spacing: 0) {
            row("waveform.path.ecg", String(localized: "HRV"), String(localized: "Heart rate variability"), snap.hrv, "ms",
                snap.hrvNormal, StrandPalette.chargeColor)
            Spacer(minLength: 4)
            row("heart.fill", String(localized: "RHR"), String(localized: "Resting heart rate"), snap.restingHr, "bpm",
                snap.restingHrNormal, StrandPalette.zone5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ symbol: String, _ label: String, _ name: String, _ value: Int?, _ unit: String,
                     _ normal: Int?, _ tint: Color) -> some View {
        let normalText = normal.map { String(localized: "Normal \($0)") }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                SmallHeader(symbol: symbol, title: label, tint: tint)
                Spacer(minLength: 0)
                if let normalText {
                    Text(normalText).font(.system(size: 13, weight: .medium)).foregroundStyle(StrandPalette.textTertiary)
                        .lineLimit(1).minimumScaleFactor(0.65)
                }
            }
            SmallFigure(text: value.map(String.init), unit: unit, size: 36)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(name))
        .accessibilityValue(Text([value.map { "\($0) \(unit)" } ?? String(localized: "No data"), normalText]
            .compactMap { $0 }.joined(separator: ", ")))
    }
}

struct RecoveryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NOOPRecoveryWidget", provider: GlanceProvider()) { entry in
            RecoveryWidgetView(entry: entry)
                .containerBackground(StrandPalette.surfaceBase, for: .widget)
        }
        .configurationDisplayName("Recovery")
        .description("Last night's HRV and resting heart rate against your normal.")
        .supportedFamilies([.systemSmall])
    }
}

struct LastWorkoutWidgetView: View {
    let entry: GlanceEntry

    var body: some View {
        if let w = entry.snapshot.lastWorkout {
            let when = Self.when(w.start, now: entry.date)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    WorkoutTypeIcon(workoutType: w.sport, size: 16, weight: .semibold, color: StrandPalette.effortColor)
                        .padding(.horizontal, 2)
                    Text(verbatim: w.sportLabel ?? w.sport).font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(StrandPalette.textPrimary)
                        .lineLimit(2).minimumScaleFactor(0.6)
                }
                SmallFigure(text: "\(w.minutes)", unit: String(localized: "min"))
                Spacer(minLength: 0)
                if let effort = w.effortDisplay {
                    HStack(spacing: 4) {
                        Text("Effort").foregroundStyle(StrandPalette.textSecondary)
                        Spacer(minLength: 0)
                        Text(verbatim: effort).monospacedDigit().foregroundStyle(StrandPalette.textPrimary)
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.7)
                    SmallBar(fill: w.effort.map { Double($0) / 100 }, tint: StrandPalette.effortColor)
                }
                Text(verbatim: when).font(.system(size: 13, weight: .medium)).foregroundStyle(StrandPalette.textSecondary)
                    .lineLimit(1).minimumScaleFactor(0.65)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Last workout"))
            .accessibilityValue(Text(verbatim: [w.sportLabel ?? w.sport, when, String(w.minutes) + " " + String(localized: "min"),
                                                w.effortDisplay.map { String(localized: "Effort") + " " + $0 }]
                .compactMap { $0 }.joined(separator: ", ")))
        } else {
            VStack(alignment: .leading, spacing: 8) {
                SmallHeader(symbol: "figure.run", title: String(localized: "Last workout"), tint: StrandPalette.effortColor)
                Text("No recent workouts").font(.system(size: 17, weight: .semibold)).foregroundStyle(StrandPalette.textTertiary)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .combine)
        }
    }

    /// "Today at 12:04", "Yesterday at 12:04", then the date alone.
    static func when(_ start: Date, now: Date, calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: now)).day ?? 0
        guard days < 2 else { return start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) }
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        f.doesRelativeDateFormatting = true
        return f.string(from: start)
    }
}

struct LastWorkoutWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NOOPLastWorkoutWidget", provider: GlanceProvider()) { entry in
            LastWorkoutWidgetView(entry: entry)
                .containerBackground(StrandPalette.surfaceBase, for: .widget)
        }
        .configurationDisplayName("Last workout")
        .description("Your latest workout: what, when, how long and how hard.")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: - Body Age

struct BodyAgeWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: GlanceEntry

    private var snap: WidgetSnapshot { entry.snapshot.asShown(at: entry.date) }
    /// Years younger (+) or older (−) than the wearer's age, when both are known.
    private var delta: Double? {
        guard let ba = snap.bodyAge, let age = snap.age else { return nil }
        return Double(age) - ba
    }
    private var tint: Color {
        guard let delta else { return StrandPalette.textTertiary }
        return delta >= 0 ? StrandPalette.statusPositive : StrandPalette.statusWarning
    }
    private var number: String { snap.bodyAge.map { String(format: "%.1f", $0) } ?? "–" }
    private var deltaLine: String {
        guard let delta else { return String(localized: "Body Age") }
        let yrs = Int(abs(delta).rounded())
        if yrs == 0 { return String(localized: "Same as your age") }
        return delta > 0
            ? (yrs == 1 ? String(localized: "1 yr younger") : String(localized: "\(yrs) yrs younger"))
            : (yrs == 1 ? String(localized: "1 yr older") : String(localized: "\(yrs) yrs older"))
    }

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Text(snap.bodyAge.map { "\(Int($0.rounded()))" } ?? "–")
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                    Text("age").font(.system(size: 12, weight: .semibold))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Body Age"))
            .accessibilityValue(Text(snap.bodyAge.map { String(localized: "\(Int($0.rounded())) years") } ?? String(localized: "No data")))
        default:
            VStack(spacing: 2) {
                Text("Body Age")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(StrandPalette.textSecondary)
                    .lineLimit(1).minimumScaleFactor(0.7)
                ZStack {
                    // Still in a widget: no timeline drives it, so it draws one frame.
                    BodyAgeGlobe(tint: tint, spinning: false, pointCount: 360).opacity(0.55)
                    Text(number)
                        .font(.system(size: 38, weight: .bold, design: .rounded))
                        .foregroundStyle(snap.bodyAge == nil ? StrandPalette.textTertiary : StrandPalette.textPrimary)
                        .shadow(color: StrandPalette.surfaceBase, radius: 5)
                        .shadow(color: StrandPalette.surfaceBase, radius: 3)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if delta != nil {
                    Text(deltaLine)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(tint)
                        .lineLimit(1).minimumScaleFactor(0.65)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Body Age"))
            .accessibilityValue(Text(snap.bodyAge == nil ? String(localized: "No data") : "\(number), \(deltaLine)"))
        }
    }
}

struct BodyAgeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NOOPBodyAgeWidget", provider: GlanceProvider()) { entry in
            BodyAgeWidgetView(entry: entry)
                .containerBackground(StrandPalette.surfaceBase, for: .widget)
        }
        .configurationDisplayName("Body Age")
        .description("Your Body Age on its globe, against your actual age.")
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

// MARK: - Sleep

struct SleepWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: GlanceEntry

    private var snap: WidgetSnapshot { entry.snapshot.asShown(at: entry.date) }
    private var asleep: String { snap.lastNightAsleepMin.map(durationText) ?? "–" }
    /// Tonight's bedtime while that night is still ahead; a plan whose wake has passed is yesterday's.
    private var bedtime: Date? {
        guard let bed = snap.tonightBedtime, let wake = snap.tonightWake, wake > entry.date else { return nil }
        return bed
    }

    var body: some View {
        switch family {
        case .accessoryInline:
            if let bedtime {
                Label { Text("Bed \(bedtime, style: .time) · slept \(asleep)") } icon: { Image(systemName: "moon.zzz.fill") }
            } else {
                Label("Slept \(asleep)", systemImage: "bed.double.fill")
            }
        case .accessoryRectangular:
            // Two lines at a size that reads at arm's length: the night, then when to go to bed.
            VStack(alignment: .leading, spacing: 2) {
                Label(asleep, systemImage: "bed.double.fill")
                    .font(.system(size: 25, weight: .bold, design: .rounded))
                    .widgetAccentable()
                if let bedtime {
                    Label { Text("Bed \(bedtime, style: .time)") } icon: { Image(systemName: "moon.zzz.fill") }
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                } else if let e = snap.lastNightEfficiency {
                    Text("\(e)% efficiency").font(.system(size: 16, weight: .semibold))
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            VStack(alignment: .leading, spacing: 3) {
                SmallHeader(symbol: "bed.double.fill", title: String(localized: "Last night"), tint: StrandPalette.restColor)
                SmallFigure(text: snap.lastNightAsleepMin.map(durationText), size: 34)
                if let e = snap.lastNightEfficiency {
                    SmallBar(fill: Double(e) / 100, tint: StrandPalette.restColor)
                    Text("\(e)% efficiency").font(.system(size: 13, weight: .medium))
                        .foregroundStyle(StrandPalette.textSecondary)
                }
                Spacer(minLength: 0)
                if let bedtime {
                    Label { Text("Bed \(bedtime, style: .time)") } icon: {
                        Image(systemName: "moon.zzz.fill").foregroundStyle(StrandPalette.restColor)
                    }
                    .labelStyle(.titleAndIcon)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(StrandPalette.textPrimary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .accessibilityElement(children: .combine)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct SleepWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NOOPSleepWidget", provider: GlanceProvider()) { entry in
            SleepWidgetView(entry: entry)
                .containerBackground(StrandPalette.surfaceBase, for: .widget)
        }
        .configurationDisplayName("Sleep")
        .description("Last night's sleep and tonight's suggested bedtime.")
        .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryInline])
    }
}
