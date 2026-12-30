import Foundation

/// Heart-rate zone 1…5 from %HR-max (bands at 60/70/80/90%). The one resolver for every surface that
/// names a live zone (the Health heart-rate card, the Live Activity), so they cannot disagree.
public enum HRZone {
    public static func zone(fraction: Double) -> Int {
        switch fraction {
        case ..<0.60: return 1
        case ..<0.70: return 2
        case ..<0.80: return 3
        case ..<0.90: return 4
        default:      return 5
        }
    }

    /// nil without a heart rate or a max to compare it with.
    public static func zone(bpm: Int?, hrMax: Int) -> Int? {
        guard let bpm, bpm > 0, hrMax > 0 else { return nil }
        return zone(fraction: min(max(Double(bpm) / Double(hrMax), 0), 1))
    }
}
