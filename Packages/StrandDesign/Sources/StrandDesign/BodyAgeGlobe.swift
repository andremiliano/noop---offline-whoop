#if !os(watchOS)
import SwiftUI

/// A sphere of points that turns slowly, for Body Age: the dots are spread evenly over a globe (a Fibonacci
/// lattice), lit by depth so the near side is bright and the far side dim, in the Body Age colour.
///
/// Cost is kept flat. It draws in one `Canvas` pass (no view per dot), ticks at most 30 times a second, and
/// only turns while `spinning` is true: Today's card turns for a few seconds when it appears and then holds
/// still; the Body Age page turns while it is open. With Reduce Motion (or Quiet motion) it is drawn still.
public struct BodyAgeGlobe: View {
    public let tint: Color
    /// Whether the globe turns at all. Callers stop it when it is not the thing being looked at.
    public var spinning: Bool = true
    public var pointCount: Int = 650

    public init(tint: Color, spinning: Bool = true, pointCount: Int = 650) {
        self.tint = tint
        self.spinning = spinning
        self.pointCount = pointCount
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var motion = NoopMotionState.shared

    private var still: Bool { !spinning || motion.poseStill(reduceMotion) }
    /// Where the globe rests when it is not turning: the angle it stopped at, so stopping never jumps.
    @State private var restAngle = 0.6

    private static func spinAngle(_ date: Date) -> Double {
        (date.timeIntervalSinceReferenceDate * 0.35).truncatingRemainder(dividingBy: 2 * .pi)
    }

    public var body: some View {
        ZStack {
            // A soft glow behind the sphere, drawn once (it never moves).
            Circle()
                .fill(RadialGradient(colors: [tint.opacity(0.22), tint.opacity(0)], center: .center,
                                     startRadius: 0, endRadius: 140))
                .blur(radius: 6)
            if still {
                // One frame and no timeline behind it: a paused TimelineView kept the render server busier
                // than none at all (measured on Today's sky, see `LiquidSky`).
                Canvas { ctx, size in draw(ctx, size, angle: restAngle) }
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    Canvas { ctx, size in draw(ctx, size, angle: Self.spinAngle(timeline.date)) }
                }
            }
        }
        .onChange(of: still) { nowStill in
            if nowStill { restAngle = Self.spinAngle(Date()) }
        }
        .accessibilityHidden(true)
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize, angle: Double) {
        let r = min(size.width, size.height) / 2 * 0.92
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let dot = max(1.6, r * 0.032)
        let ca = cos(angle), sa = sin(angle)
        let ct = cos(0.35), st = sin(0.35)
        // Dots are binned into depth bands and each band is filled once: 8 fills a frame instead of one
        // per dot, with the same near-bright / far-dim look.
        var bands = [Path](repeating: Path(), count: Self.bandCount)
        for p in Self.lattice(pointCount) {
            // Turn about the vertical axis, with a slight tilt so the poles read.
            let x = p.x * ca + p.z * sa
            let z = -p.x * sa + p.z * ca
            let y = p.y * ct - z * st
            let near = (z * ct + p.y * st + 1) / 2              // 0 far … 1 near
            let band = min(Self.bandCount - 1, Int(near * Double(Self.bandCount)))
            let s = dot * (0.55 + 0.45 * near)
            bands[band].addEllipse(in: CGRect(x: c.x + x * r - s / 2, y: c.y - y * r - s / 2,
                                              width: s, height: s))
        }
        for (i, path) in bands.enumerated() {
            let light = 0.12 + 0.88 * (Double(i) + 0.5) / Double(Self.bandCount)
            ctx.fill(path, with: .color(tint.opacity(light)))
        }
    }

    private static let bandCount = 8

    /// Points spread evenly over a unit sphere. Cached per count: the lattice never changes.
    private static var cache: [Int: [(x: Double, y: Double, z: Double)]] = [:]
    static func lattice(_ n: Int) -> [(x: Double, y: Double, z: Double)] {
        if let hit = cache[n] { return hit }
        let golden = Double.pi * (3 - 5.0.squareRoot())
        let pts = (0..<n).map { i -> (x: Double, y: Double, z: Double) in
            let y = 1 - (Double(i) + 0.5) / Double(n) * 2
            let radius = (1 - y * y).squareRoot()
            let theta = golden * Double(i)
            return (cos(theta) * radius, y, sin(theta) * radius)
        }
        cache[n] = pts
        return pts
    }
}
#endif
