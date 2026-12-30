import SwiftUI
import StrandDesign

/// One-tap ways from Today into the screens that otherwise sit behind More: Health (live heart rate,
/// Fitness Age, Vitality), Stress, Workouts, Insights and the metric Explorer. Each tile pushes its
/// `TabRoute` value, so back and re-tapping Today behave as for every other first hop from Today.
struct GlanceShortcuts: View {
    private struct Shortcut: Identifiable {
        let route: TabRoute
        let title: String
        let icon: String
        var id: String { title }
    }

    private var items: [Shortcut] {
        [
            Shortcut(route: .health, title: String(localized: "Health"), icon: "heart.text.square"),
            Shortcut(route: .stress, title: String(localized: "Stress"), icon: "waveform.path.ecg"),
            Shortcut(route: .workouts, title: String(localized: "Workouts"), icon: "figure.run"),
            Shortcut(route: .insights, title: String(localized: "Insights"), icon: "lightbulb"),
            Shortcut(route: .metricExplorer, title: String(localized: "Explore"), icon: "chart.xyaxis.line"),
        ]
    }

    var body: some View {
        // Five equal tiles across the width: all visible at once, no sideways scroll to discover.
        // When a label cannot fit its fifth at full size (it "Approfondimenti", es "Entrenamientos",
        // a narrow phone) the tiles fall back to a 3-column grid instead of clipping the word.
        ViewThatFits(in: .horizontal) {
            // Full-size labels in the row, so ViewThatFits measures the real word widths and moves on
            // rather than letting minimumScaleFactor squeeze them.
            HStack(spacing: NoopMetrics.space2) { links(fullSizeLabels: true) }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: NoopMetrics.space2), count: 3),
                      spacing: NoopMetrics.space2) { links(fullSizeLabels: false) }
        }
    }

    private func links(fullSizeLabels: Bool) -> some View {
        ForEach(items) { item in
            NavigationLink(value: item.route) { tile(item, fullSizeLabel: fullSizeLabels) }
                .buttonStyle(LiquidPressStyle())
        }
    }

    private func tile(_ item: Shortcut, fullSizeLabel: Bool) -> some View {
        VStack(spacing: 6) {
            Image(systemName: item.icon)
                .font(StrandFont.headline)
                .foregroundStyle(StrandPalette.accent)
                .frame(height: 24)                       // one icon box, so every label sits on one line
                .accessibilityHidden(true)
            Text(verbatim: item.title)
                .font(StrandFont.caption.weight(.medium))
                .foregroundStyle(StrandPalette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(fullSizeLabel ? 1 : 0.7)
                .fixedSize(horizontal: fullSizeLabel, vertical: false)
        }
        .frame(maxWidth: .infinity, minHeight: 64)
        .padding(.horizontal, 4)
        .background(NoopPanelSurface(cornerRadius: NoopVisualStyle.compactRadius))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
