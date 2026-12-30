import Foundation
import WhoopStore

/// Today's Effort target (#2463 Glance): the range of Effort worth aiming for given today's Charge,
/// so the day has a sensible goal rather than "as high as possible".
///
/// The band is the wearer's own: a slice of their recent daily Effort, higher on a green Charge than on
/// a yellow or red one. Trials of recovery-guided training judge a day against the person's own baseline,
/// and a fixed band sat above nearly every day some wearers ever reach. Until there is enough history it
/// is the fixed mapping (`CoupledView.optimalStrainRange`, #43). Every surface and the target
/// notification resolve it here. The Kotlin twin still uses the fixed mapping.
enum EffortTarget {

    /// Where today's Effort sits against the target band.
    enum Standing: Equatable {
        /// Below the band; `toGo` is the distance to its lower edge, on the display scale.
        case below(toGo: Double)
        case within
        case above
    }

    /// Top of the Effort axis on `scale`.
    static func axisMax(_ scale: EffortScale) -> Double {
        scale == .whoop ? 21 : 100
    }

    /// Days of Effort looked back over, and how many of them must be scored before the band is personal.
    static let historyDays = 60, minHistory = 14

    /// The target band for `day` on `scale`, from the finished days before it (`days` in date order).
    /// Red reaches up to the wearer's 30th percentile, yellow from there to the 60th, green to the 90th.
    /// Nil when Charge is unknown, as below.
    static func band(charge: Double?, scale: EffortScale, day: String, days: [DailyMetric]) -> ClosedRange<Double>? {
        guard let charge else { return nil }
        let past = days.reversed().lazy.filter { $0.day < day }.prefix(historyDays).compactMap(\.strain).sorted()
        guard past.count >= minHistory else { return band(charge: charge, scale: scale) }
        func percentile(_ p: Double) -> Double {
            let x = p * Double(past.count - 1), i = Int(x)
            return past[i] + (past[min(i + 1, past.count - 1)] - past[i]) * (x - Double(i))
        }
        let band: ClosedRange<Double>
        switch charge {
        case 67...:   band = percentile(0.6)...percentile(0.9)
        case 34..<67: band = percentile(0.3)...percentile(0.6)
        default:      band = min(4 / UnitFormatter.effortScaleFactor, percentile(0.3))...percentile(0.3)
        }
        return UnitFormatter.effortValue(band.lowerBound, scale: scale)...UnitFormatter.effortValue(band.upperBound, scale: scale)
    }

    /// The fixed band on `scale`, or nil when Charge is unknown (calibrating / unscored), in which case
    /// no target is shown rather than a guessed one.
    static func band(charge: Double?, scale: EffortScale) -> ClosedRange<Double>? {
        guard let b = CoupledView.optimalStrainRange(recovery: charge) else { return nil }
        let lo = Double(b.lowerBound), hi = Double(b.upperBound)
        switch scale {
        case .whoop:   return lo...hi
        // The band is defined on the 0–21 axis; the 0–100 display is the same value divided back out of
        // `UnitFormatter.effortScaleFactor`, the exact inverse of how the 0–21 display is produced.
        case .hundred: return (lo / UnitFormatter.effortScaleFactor)...(hi / UnitFormatter.effortScaleFactor)
        }
    }

    /// Today's standing, with `effort` already on the same scale as `band`. Nil without both.
    static func standing(effort: Double?, band: ClosedRange<Double>?) -> Standing? {
        guard let effort, let band else { return nil }
        if effort < band.lowerBound { return .below(toGo: band.lowerBound - effort) }
        if effort > band.upperBound { return .above }
        return .within
    }
}
