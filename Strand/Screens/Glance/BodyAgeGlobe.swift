import SwiftUI
import StrandDesign

/// An age read-out on a globe: the number over a `BodyAgeGlobe` that turns for a few seconds when it
/// appears, then holds still. Used wherever the app states an age (Body Age, Fitness Age), never for
/// 0-100 scores, which keep their rings.
struct AgeGlobeBadge<Label: View>: View {
    let tint: Color
    var pointCount: Int = 300
    @ViewBuilder let label: () -> Label
    @State private var spinning = true

    var body: some View {
        ZStack {
            BodyAgeGlobe(tint: tint, spinning: spinning, pointCount: pointCount)
            label().shadow(color: .black.opacity(0.6), radius: 6)
        }
        .task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            spinning = false
        }
    }
}

/// The Body Age card's header: the globe behind the number, the gap to your actual age beside it; the
/// caller supplies the surface. The globe turns for a few seconds as the card appears, then holds still.
struct GlanceBodyAgeCard: View {
    let bodyAge: Double
    let age: Int
    var expanded = false

    @State private var spinning = true

    var body: some View {
        let delta = Double(age) - bodyAge
        let tint = delta >= 0 ? StrandPalette.statusPositive : StrandPalette.statusWarning
        HStack(spacing: NoopMetrics.space4) {
            ZStack {
                BodyAgeGlobe(tint: tint, spinning: spinning, pointCount: 360)
                Text(verbatim: String(format: "%.1f", locale: AppLanguage.activeLocale, bodyAge))
                    .font(StrandFont.number(26))
                    .foregroundStyle(StrandPalette.textPrimary)
                    .shadow(color: .black.opacity(0.6), radius: 6)
            }
            .frame(width: 110, height: 110)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: String(localized: "Body Age").uppercased())
                    .font(StrandFont.overline).tracking(1.6)
                    .foregroundStyle(StrandPalette.textSecondary)
                Text(verbatim: BodyAgeText.delta(yrs: Int(abs(delta).rounded()), younger: delta >= 0))
                    .font(StrandFont.headline)
                    .foregroundStyle(tint)
                Text("An estimate from your heart rate, sleep and activity.")
                    .font(StrandFont.caption)
                    .foregroundStyle(StrandPalette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.down").font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.textTertiary)
                .rotationEffect(.degrees(expanded ? 180 : 0))
        }
        .task(id: expanded) {
            // A few seconds' turn on arrival and on each open, then still: a card read many times a day.
            spinning = true
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            spinning = false
        }
        .accessibilityElement(children: .combine)
    }
}
