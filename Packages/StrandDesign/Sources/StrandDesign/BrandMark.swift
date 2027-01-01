import SwiftUI

/// The Yoop logo mark, matching the default app icon: a white Y inside three arcs, one per daily score
/// (Charge, Effort, Rest). Everything scales from `size`; the arcs use the score tokens, so they follow
/// the chosen colour style.
public struct BrandMark: View {

    /// Edge length of the square mark; everything scales from this.
    public var size: CGFloat

    public init(size: CGFloat = 120) {
        self.size = size
    }

    public var body: some View {
        ZStack {
            Circle().fill(.black)
            Circle().strokeBorder(StrandPalette.hairline, lineWidth: max(1, size * 0.008))
            arc(from: -80, StrandPalette.chargeColor)
            arc(from: 40, StrandPalette.effortColor)
            arc(from: 160, StrandPalette.restColor)
            YStroke().stroke(.white, style: StrokeStyle(lineWidth: size * 0.055, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Yoop"))
        .accessibilityAddTraits(.isImage)
    }

    /// 100 degrees of ring, clockwise from `start` (0 is 3 o'clock), leaving a gap before the next one.
    private func arc(from start: Double, _ color: Color) -> some View {
        Circle()
            .trim(from: 0, to: 100.0 / 360)
            .stroke(color, style: StrokeStyle(lineWidth: size * 0.045, lineCap: .round))
            .rotationEffect(.degrees(start))
            .frame(width: size * 0.74, height: size * 0.74)
    }
}

private struct YStroke: Shape {
    func path(in rect: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
        }
        var path = Path()
        path.move(to: p(0.363, 0.34))
        path.addLine(to: p(0.5, 0.518))
        path.addLine(to: p(0.637, 0.34))
        path.move(to: p(0.5, 0.518))
        path.addLine(to: p(0.5, 0.684))
        return path
    }
}

#if DEBUG
#Preview("BrandMark — sizes") {
    VStack(spacing: 40) {
        BrandMark(size: 120)
        HStack(spacing: 28) {
            BrandMark(size: 72)
            BrandMark(size: 44)
            BrandMark(size: 28)
        }
    }
    .padding(48)
    .frame(width: 420, height: 460)
    .background(StrandPalette.surfaceBase)
    .preferredColorScheme(.dark)
}
#endif
