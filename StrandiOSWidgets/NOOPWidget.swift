import WidgetKit
import SwiftUI
import StrandDesign

/// Timeline entry backed by the latest `WidgetSnapshot` the app published into the App Group.
struct NOOPEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct NOOPProvider: TimelineProvider {
    func placeholder(in context: Context) -> NOOPEntry {
        NOOPEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (NOOPEntry) -> Void) {
        let fallback: WidgetSnapshot = context.isPreview ? .placeholder : .unavailable
        completion(NOOPEntry(date: Date(), snapshot: WidgetSnapshot.load() ?? fallback))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NOOPEntry>) -> Void) {
        WidgetStyle.apply()
        // Gallery previews use `placeholder(in:)` / getSnapshot's preview branch. A real timeline
        // with no shared snapshot must show missing data honestly, never plausible sample numbers.
        let snap = WidgetSnapshot.load() ?? .unavailable
        // Refresh roughly every 15 minutes; the app also forces a reload when it publishes fresh data.
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: [NOOPEntry(date: Date(), snapshot: snap)], policy: .after(next)))
    }
}

/// The glanceable widget — the iOS analogue of the macOS menu-bar extra.
/// Home Screen families mirror Today's hero trio (Charge · Effort · Rest) as score rings. Lock Screen
/// accessories are compact: a single line, a gauge, or the rectangular glyph-over-value trio.
struct NOOPWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NOOPEntry

    private var snap: WidgetSnapshot { entry.snapshot.asShown(at: entry.date) }

    var body: some View {
        switch family {
        case .accessoryCircular:
            recoveryGauge
        case .accessoryInline:
            Text(inlineText)
        case .accessoryRectangular:
            rectangular
        case .systemLarge:
            large
        case .systemMedium:
            medium
        default:
            // systemSmall (and any future compact family)
            small
        }
    }

    // MARK: - Colours (match Today's GlowRing domain constants)

    /// The WHOOP look colours Charge by its band (red / yellow / green), as the app's ring does.
    private var chargeColor: Color {
        guard let r = snap.recovery else { return StrandPalette.textTertiary }
        return StrandPalette.isWhoop ? StrandPalette.recoveryColor(Double(r)) : StrandPalette.chargeColor
    }

    /// Fixed domain accent — same as `TodayView.effortRing` (`StrandPalette.effortColor`), not the
    /// value-sampled `effortTint` ramp the old footer bolt used.
    private var effortColor: Color {
        snap.effort != nil ? StrandPalette.effortColor : StrandPalette.textTertiary
    }

    private var restColor: Color {
        snap.rest != nil ? StrandPalette.restColor : StrandPalette.textTertiary
    }

    /// Effort centre/accessory text: pre-formatted #313 display when present, else whole-number 0–100.
    private var effortText: String? {
        snap.effortDisplay ?? snap.effort.map(String.init)
    }

    private var inlineText: String {
        var parts: [String] = []
        if let r = snap.recovery { parts.append(String(localized: "Charge \(r)%")) }
        if let b = snap.bpm { parts.append("\(b) bpm") }
        return parts.isEmpty ? "Yoop" : parts.joined(separator: " · ")
    }

    // MARK: - Lock Screen accessories

    private var recoveryGauge: some View {
        Gauge(value: Double(snap.recovery ?? 0), in: 0...100) {
            Image(systemName: ScoreKind.charge.symbol)
        } currentValueLabel: {
            Text(snap.recovery.map { "\($0)" } ?? "–").font(.system(.title2, design: .rounded).weight(.bold))
        }
        .gaugeStyle(.accessoryCircular)
        .tint(chargeColor)
    }

    /// Lock-Screen rectangular accessory: Charge · Effort · Rest as three large numbers, each under its name and
    /// over a bar of how full it is. The three rings this replaces left 13 pt numbers, too small at arm's length.
    private var rectangular: some View {
        HStack(alignment: .top, spacing: 8) {
            AccessoryFigure(label: String(localized: "Charge"), text: snap.recovery.map(String.init),
                            fill: Double(snap.recovery ?? 0) / 100, tint: chargeColor)
            AccessoryFigure(label: String(localized: "Effort"), text: effortText,
                            fill: Double(snap.effort ?? 0) / 100, tint: effortColor)
            AccessoryFigure(label: String(localized: "Rest"), text: snap.rest.map(String.init),
                            fill: Double(snap.rest ?? 0) / 100, tint: restColor)
        }
    }

    // MARK: - Home Screen: systemSmall

    /// Compact three-ring hero with today's steps in the header and live HR + strap battery underneath.
    /// Diameter is capped so three circles fit the narrowest systemSmall content width (SE ~128pt after padding).
    private var small: some View {
        VStack(spacing: 6) {
            headerRow
            // 40pt × 3 = 120 ≤ 128 (SE) / 138 (15 Pro) content widths after 10pt padding.
            scoreRings(diameter: 40, lineWidth: 4, labelFont: .system(size: 9, weight: .medium))
            Spacer(minLength: 0)
            vitalsFooter(compact: true)
        }
        .padding(10)
    }

    // MARK: - Home Screen: systemMedium

    /// Wider three-ring row with room for a fuller vitals footer (live HR + strap battery).
    private var medium: some View {
        VStack(spacing: 8) {
            headerRow
            scoreRings(diameter: 72, lineWidth: 7, labelFont: .caption2)
            Spacer(minLength: 0)
            vitalsFooter(compact: false)
        }
        .padding(12)
    }

    // MARK: - Home Screen: systemLarge

    /// Rings on top, then the richer stat grid (HRV, RHR, live HR, battery) — "show me more".
    private var large: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerRow
            scoreRings(diameter: 88, lineWidth: 8, labelFont: .caption)
            Divider()
            HStack(alignment: .top, spacing: 0) {
                statCell("HRV", value: snap.hrv.map { "\($0)" }, unit: "ms",
                         name: String(localized: "Heart rate variability"),
                         spoken: snap.hrv.map { String(localized: "\($0) milliseconds") })
                statCell(String(localized: "Rest HR"), value: snap.restingHr.map { "\($0)" }, unit: "bpm",
                         name: String(localized: "Resting heart rate"),
                         spoken: snap.restingHr.map { String(localized: "\($0) beats per minute") })
                statCell(String(localized: "HR"), value: snap.bpm.map { "\($0)" }, unit: "bpm",
                         name: String(localized: "Heart rate"),
                         spoken: snap.bpm.map { String(localized: "\($0) beats per minute") })
                statCell(String(localized: "Battery"), value: snap.batteryPct.map { "\($0)%" },
                         name: String(localized: "Strap battery"),
                         spoken: snap.batteryPct.map { String(localized: "\($0) percent") })
            }
            Spacer(minLength: 0)
        }
        .padding(16)
    }

    // MARK: - Shared pieces

    private var headerRow: some View {
        HStack {
            Text(verbatim: "Yoop")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(StrandPalette.textSecondary)
            Spacer()
            // Today's steps, small in the corner (the same count Today shows).
            if let steps = snap.steps {
                Label(steps.formatted(), systemImage: "figure.walk")
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(StrandPalette.textSecondary)
                    .labelStyle(.titleAndIcon)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("\(steps) steps today"))
            }
            Circle()
                .fill(snap.bonded ? StrandPalette.statusPositive : StrandPalette.statusCritical)
                .frame(width: 8, height: 8)
                .accessibilityLabel(snap.bonded ? Text("Connected") : Text("Disconnected"))
        }
    }

    /// The Today hero trio as static score rings (widget-safe: no draw-in animation / onAppear race).
    /// Order matches TodayView: Charge · Effort · Rest. Each cell is honest-null ("–") until scored.
    /// "%" after Charge and Rest in the WHOOP-like look, as on Today's rings.
    private var percentSuffix: String { StrandPalette.isWhoop ? "%" : "" }

    private func scoreRings(diameter: CGFloat, lineWidth: CGFloat, labelFont: Font) -> some View {
        // The WHOOP-like look draws thinner rings, as Today does.
        let lineWidth = StrandPalette.isWhoop ? max(3, lineWidth * 0.7) : lineWidth
        return HStack(alignment: .top, spacing: 0) {
            WidgetScoreRing(
                text: snap.recovery.map(String.init),
                suffix: percentSuffix,
                fraction: snap.recovery.map { Double($0) / 100 },
                label: String(localized: "Charge"),
                color: chargeColor,
                diameter: diameter,
                lineWidth: lineWidth,
                labelFont: labelFont,
                accessibilityOutOf: 100
            )
            WidgetScoreRing(
                text: effortText,
                // Fill is always the stored 0–100 axis so WHOOP 0–21 and native 0–100 agree on arc length.
                fraction: snap.effort.map { Double($0) / 100 },
                label: String(localized: "Effort"),
                color: effortColor,
                diameter: diameter,
                lineWidth: lineWidth,
                labelFont: labelFont,
                accessibilityOutOf: (snap.effortWhoop == true) ? 21 : 100
            )
            WidgetScoreRing(
                text: snap.rest.map(String.init),
                suffix: percentSuffix,
                fraction: snap.rest.map { Double($0) / 100 },
                label: String(localized: "Rest"),
                color: restColor,
                diameter: diameter,
                lineWidth: lineWidth,
                labelFont: labelFont,
                accessibilityOutOf: 100
            )
        }
        .frame(maxWidth: .infinity)
    }

    /// Home-Screen footer: heart rate, HRV, strap battery, under the score rings.
    ///
    /// `heart.fill` is HR and `waveform.path.ecg` is HRV, which is the metric pairing the rest of the app
    /// uses — `TodayView` renders them as adjacent rows that way, and `DashboardCards`,
    /// `TodayCustomizationMetadata`, `MetricCatalog` and this extension's own Live Activity all agree.
    /// The two were inverted here from #1022 until #1795 reported it.
    ///
    /// The inversion was an easy one to make and is worth naming so it is not "corrected" back:
    /// `waveform.path.ecg` IS the right symbol for Live HR as a FEATURE — `RootView`, `RootTabView` and
    /// `HomeScreenQuickActions` all use it for the Live screen. As a METRIC icon it belongs to HRV, and
    /// this footer is the one place that renders both metrics side by side, where the collision is the
    /// entire problem: nothing here carries a text label, so the glyph is the only thing naming a number.
    private func vitalsFooter(compact: Bool) -> some View {
        HStack {
            vital(symbol: "heart.fill", text: snap.bpm.map(String.init),
                  name: String(localized: "Heart rate"), spoken: snap.bpm.map { String(localized: "\($0) beats per minute") })
            Spacer()
            if !compact, let hrv = snap.hrv {
                vital(symbol: "waveform.path.ecg", text: "\(hrv)",
                      name: String(localized: "Heart rate variability"), spoken: String(localized: "\(hrv) milliseconds"))
                Spacer()
            }
            vital(symbol: "battery.50", text: snap.batteryPct.map { "\($0)%" },
                  name: String(localized: "Strap battery"), spoken: snap.batteryPct.map { String(localized: "\($0) percent") })
        }
        .font(.caption2)
        .foregroundStyle(StrandPalette.textSecondary)
        .labelStyle(.titleAndIcon)
    }

    /// One footer vital. `spoken` is carried separately from the rendered `text` because VoiceOver gets
    /// neither of the two things a sighted reader uses here: the glyph that names the metric, and the
    /// unit, which the footer shows for none of them. Without this a reader hears "58", "64", "84 percent"
    /// — three anonymous numbers. Same reasoning as the lock-screen cells, which #1715 fixed for the lock
    /// screen; this footer predates it.
    private func vital(symbol: String, text: String?, name: String, spoken: String?) -> some View {
        Label(text ?? "–", systemImage: symbol)
            // Collapse first, like `miniRing` and `WidgetScoreRing` already do. A `Label` under
            // `.titleAndIcon` renders an image beside a text, so without this the bare number stays its
            // own element and whether the label below wins is SwiftUI container semantics rather than
            // something this file decides. Every other labelled graphic here ignores its children.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(name))
            .accessibilityValue(Text(spoken ?? String(localized: "No data")))
    }

    /// One labelled stat in the large grid — value over a caption, equal-width so the columns align.
    ///
    /// `name` and `spoken` exist because the on-screen caption is abbreviated for width and the unit is a
    /// separate view: read as-is, VoiceOver produces "64", "ms", "HRV" — three fragments, value before
    /// label, with "ms" and "bpm" spelled out letter by letter. Collapsing to one element lets the cell
    /// speak "Heart rate variability, 64 milliseconds". `spoken` falls back to the rendered value rather
    /// than to "No data", so a caller that omits it degrades to the old reading instead of lying.
    private func statCell(_ label: String, value: String?, unit: String? = nil,
                          tint: Color = StrandPalette.textPrimary,
                          name: String? = nil, spoken: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value ?? "–")
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .foregroundStyle(value == nil ? StrandPalette.textTertiary : tint)
                if let unit, value != nil {
                    Text(unit).font(.caption2).foregroundStyle(StrandPalette.textTertiary)
                }
            }
            Text(label).font(.caption2).foregroundStyle(StrandPalette.textTertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(name ?? label))
        .accessibilityValue(Text(spoken ?? value ?? String(localized: "No data")))
    }
}

// MARK: - WidgetScoreRing

/// A static, widget-safe score ring: full-circle track + solid arc + centre number + caption.
/// Deliberately avoids `GlowRing`'s draw-in `@State` animation — WidgetKit timelines don't reliably
/// fire `onAppear`, so an animated ring can freeze empty (0 fill) until the next timeline rebuild.
private struct WidgetScoreRing: View {
    /// Centre read-out already formatted (whole number, or one-decimal WHOOP Effort).
    let text: String?
    /// Drawn after the number, smaller ("%" in the WHOOP-like look).
    var suffix: String = ""
    /// Arc fill 0…1; nil draws the empty track only (unscored).
    let fraction: Double?
    let label: String
    let color: Color
    let diameter: CGFloat
    let lineWidth: CGFloat
    let labelFont: Font
    let accessibilityOutOf: Int

    private var clampedFraction: CGFloat {
        guard let fraction else { return 0 }
        return CGFloat(min(max(fraction, 0), 1))
    }

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .stroke(StrandPalette.textPrimary.opacity(0.10),
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                if fraction != nil {
                    Circle()
                        // A genuine zero still draws a round-cap bead so scored-0 reads as data, not absence.
                        .trim(from: 0, to: max(0.0001, clampedFraction))
                        .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                (Text(text ?? "–").font(StrandFont.rounded(diameter * 0.34, weight: .bold))
                    + Text(verbatim: text == nil ? "" : suffix).font(StrandFont.rounded(diameter * 0.17, weight: .semibold)))
                    .foregroundStyle(text == nil ? StrandPalette.textTertiary : StrandPalette.textPrimary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.horizontal, lineWidth + 2)
            }
            .frame(width: diameter, height: diameter)
            Text(label)
                .font(labelFont)
                .foregroundStyle(StrandPalette.textTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(text.map { "\($0) out of \(accessibilityOutOf)" } ?? "unavailable"))
    }
}

/// One figure of a Lock Screen rectangle: its name, the number as large as the space allows, and an optional
/// bar of how full it is. `.primary` off the gallery, where the Lock Screen turns any tint to an arbitrary grey.
struct AccessoryFigure: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let label: String
    let text: String?
    var fill: Double? = nil
    var tint: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .minimumScaleFactor(0.75)
            Text(text ?? "–")
                .font(.system(size: 27, weight: .bold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.55)
                .widgetAccentable()
            if let fill {
                Capsule().fill(.primary.opacity(0.25))
                    .overlay(alignment: .leading) {
                        GeometryReader { geo in
                            Capsule().fill(renderingMode == .fullColor ? tint : .primary)
                                .frame(width: geo.size.width * min(1, max(0, fill)))
                        }
                    }
                    .frame(height: 5)
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(text ?? String(localized: "No data")))
    }
}

struct NOOPWidget: Widget {
    let kind = "NOOPWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: NOOPProvider()) { entry in
            if #available(iOS 17.0, *) {
                NOOPWidgetView(entry: entry)
                    .containerBackground(StrandPalette.surfaceBase, for: .widget)
            } else {
                NOOPWidgetView(entry: entry)
                    .padding()
                    .background(StrandPalette.surfaceBase)
            }
        }
        .configurationDisplayName("NOOP")
        .description("Charge, Effort and Rest as score rings, plus live HR and strap battery at a glance.")
        .supportedFamilies([
            .systemSmall, .systemMedium, .systemLarge,
            .accessoryCircular, .accessoryInline, .accessoryRectangular
        ])
    }
}
