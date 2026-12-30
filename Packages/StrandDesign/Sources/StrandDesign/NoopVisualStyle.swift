import SwiftUI

// MARK: - NOOP visual foundation
//
// These tokens describe the visual treatment used by NOOP's existing views. They deliberately
// contain no navigation, state, or domain semantics: screens keep their current hierarchy and data
// bindings, while cards, gauges, typography, and chrome share one maintainable source of truth.

public enum NoopVisualStyle {
    // Neutral, low-chroma surfaces sampled from the supplied dark-mode reference. The WHOOP-like look
    // (`ChartStyle.whoop`) sits darker and flatter in dark mode: a near-black canvas, cards a step above it
    // and rims barely there, so the coloured rings and figures carry the screen. Light mode is the same in
    // both. Each variant is built once (`static let`, see #2393); the accessor only picks between them.
    public static var canvas: Color { StrandPalette.isWhoop ? Whoop.canvas : Base.canvas }
    public static var surface: Color { StrandPalette.isWhoop ? Whoop.surface : Base.surface }
    public static var surfaceTop: Color { StrandPalette.isWhoop ? Whoop.surfaceTop : Base.surfaceTop }
    public static var surfaceBottom: Color { StrandPalette.isWhoop ? Whoop.surfaceBottom : Base.surfaceBottom }
    public static var inset: Color { StrandPalette.isWhoop ? Whoop.inset : Base.inset }
    public static var border: Color { StrandPalette.isWhoop ? Whoop.border : Base.border }
    public static var borderHighlight: Color { StrandPalette.isWhoop ? Whoop.borderHighlight : Base.borderHighlight }
    public static var divider: Color { StrandPalette.isWhoop ? Whoop.divider : Base.divider }

    private enum Base {
        static let canvas = Color(light: "#F3F4F6", dark: "#1D1E23")
        static let surface = Color(light: "#FFFFFF", dark: "#2A2C34")
        static let surfaceTop = Color(light: "#FFFFFF", dark: "#30323B")
        static let surfaceBottom = Color(light: "#F4F5F7", dark: "#282A31")
        static let inset = Color(light: "#E8E9ED", dark: "#23252C")
        static let border = Color(light: "#D8DAE0", dark: "#373A44")
        static let borderHighlight = Color(light: "#FFFFFF", dark: "#4B4E59")
        static let divider = Color(light: "#E4E5E9", dark: "#383A43")
    }

    private enum Whoop {
        static let canvas = Color(light: "#F3F4F6", dark: "#0B0C0E")
        static let surface = Color(light: "#FFFFFF", dark: "#17191C")
        static let surfaceTop = Color(light: "#FFFFFF", dark: "#1B1D21")
        static let surfaceBottom = Color(light: "#F4F5F7", dark: "#15171A")
        static let inset = Color(light: "#E8E9ED", dark: "#111315")
        static let border = Color(light: "#D8DAE0", dark: "#25282D")
        static let borderHighlight = Color(light: "#FFFFFF", dark: "#2B2E33")
        static let divider = Color(light: "#E4E5E9", dark: "#24272B")
    }

    public static let primaryText = Color(light: "#17181C", dark: "#F7F7FA")
    public static let secondaryText = Color(light: "#555861", dark: "#C3C4CA")
    public static let tertiaryText = Color(light: "#7D808A", dark: "#7D7F88")

    public static let mint = Color(light: "#149A78", dark: "#69DDB8")
    public static let mintDeep = Color(light: "#0D765C", dark: "#13A982")
    public static let mintGlow = Color(light: "#38C99E", dark: "#54E6BD")

    /// Tighter corners in the WHOOP-like look (its cards sit around 14 pt against this app's 22).
    public static var cardRadius: CGFloat { StrandPalette.isWhoop ? 14 : 22 }
    public static var compactRadius: CGFloat { StrandPalette.isWhoop ? 12 : 16 }
    public static let pillRadius: CGFloat = 999
    public static let pagePadding: CGFloat = 16
    public static let cardPadding: CGFloat = 16
    public static let itemGap: CGFloat = 12
    public static let sectionGap: CGFloat = 26
}

/// Shared card/panel treatment: a solid surface on iOS, gradient and soft elevation elsewhere.
/// `tint` is intentionally faint so metric identity never turns the whole card into a coloured tile.
public struct NoopPanelSurface: View {
    public var tint: Color?
    public var cornerRadius: CGFloat
    public var elevated: Bool
    public var surfaceOpacity: Double
    #if !os(iOS)
    @Environment(\.colorScheme) private var scheme
    #endif

    public init(
        tint: Color? = nil,
        cornerRadius: CGFloat = NoopVisualStyle.cardRadius,
        elevated: Bool = false,
        surfaceOpacity: Double = 1
    ) {
        self.tint = tint
        self.cornerRadius = cornerRadius
        self.elevated = elevated
        self.surfaceOpacity = surfaceOpacity
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        #if os(iOS)
        // Scrolling stacks contain many panels. Layered translucent gradients and blurred shadows
        // multiply their compositing work, so iOS uses one theme-aware fill and a thin tinted rim.
        // This changes decorative depth only; card geometry and the design-system colors stay the same.
        shape
            .fill(NoopVisualStyle.surface)
            .overlay(shape.strokeBorder(
                tint?.opacity(0.14) ?? NoopVisualStyle.borderHighlight.opacity(elevated ? 0.9 : 0.65),
                lineWidth: 0.8
            ))
            .opacity(surfaceOpacity)
        #else
        shape
            .fill(
                LinearGradient(
                    colors: [NoopVisualStyle.surfaceTop, NoopVisualStyle.surfaceBottom],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay {
                if let tint {
                    shape.fill(
                        LinearGradient(
                            colors: [tint.opacity(0.055), tint.opacity(0.012), .clear],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
            }
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [NoopVisualStyle.borderHighlight.opacity(0.72), NoopVisualStyle.border.opacity(0.52)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.8
                )
            )
            .shadow(
                color: scheme == .dark ? .black.opacity(elevated ? 0.34 : 0.18) : .black.opacity(0.10),
                radius: elevated ? 18 : 9,
                x: 0,
                y: elevated ? 10 : 5
            )
            .opacity(surfaceOpacity)
        #endif
    }
}

/// Shared edge-to-edge chrome for sheet and split-view headers. Unlike a card it has no
/// rounded outline or elevation, but it uses the same top-lit surface ramp and divider token.
public struct NoopChromeSurface: View {
    public init() {}

    public var body: some View {
        LinearGradient(
            colors: [NoopVisualStyle.surfaceTop, NoopVisualStyle.surfaceBottom],
            startPoint: .top,
            endPoint: .bottom
        )
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(NoopVisualStyle.divider)
                .frame(height: 0.5)
        }
    }
}

public extension View {
    func noopPanel(
        tint: Color? = nil,
        cornerRadius: CGFloat = NoopVisualStyle.cardRadius,
        elevated: Bool = false,
        surfaceOpacity: Double = 1
    ) -> some View {
        background {
            NoopPanelSurface(
                tint: tint,
                cornerRadius: cornerRadius,
                elevated: elevated,
                surfaceOpacity: surfaceOpacity
            )
        }
    }
}
