import Foundation
#if os(iOS)
import CoreMotion
#endif

/// One-shot HISTORICAL phone step count for a finished workout window `[start, end]` (#398).
///
/// CoreMotion's `CMPedometer` retains ~7 days of step history on-device, so a manual-workout summary can
/// show the phone's own step tally for a walk WITHOUT any live motion updates or a persistent sensor
/// subscription — a single historical query at display time, reconciled against the strap's own counter.
/// iOS only (`CMPedometer` is unavailable on macOS); the macOS build gets `nil` and falls back to strap
/// steps. `nil` always means "no phone steps" (unavailable / not authorized / query failed), never a
/// fabricated zero.
enum WorkoutPedometer {
    #if os(iOS)
    private static let pedometer = CMPedometer()

    /// The phone's step count between two unix-second bounds, or `nil` when steps can't be counted, Motion
    /// access is denied/restricted, the window is empty, or the query fails. The first call on a fresh
    /// install triggers the Motion & Fitness permission prompt (see `NSMotionUsageDescription`).
    static func steps(fromSec: Int, toSec: Int) async -> Int? {
        guard fromSec < toSec, CMPedometer.isStepCountingAvailable() else { return nil }
        switch CMPedometer.authorizationStatus() {
        case .denied, .restricted: return nil
        default: break
        }
        let start = Date(timeIntervalSince1970: TimeInterval(fromSec))
        let end = Date(timeIntervalSince1970: TimeInterval(toSec))
        return await withCheckedContinuation { (cont: CheckedContinuation<Int?, Never>) in
            pedometer.queryPedometerData(from: start, to: end) { data, _ in
                cont.resume(returning: data?.numberOfSteps.intValue)
            }
        }
    }

    /// The phone's own distance estimate (metres) over the window: Apple's stride model, calibrated by
    /// the phone's GPS walks and runs. `nil` under the same conditions as `steps`, or when it has none.
    static func distanceM(fromSec: Int, toSec: Int) async -> Double? {
        guard fromSec < toSec, CMPedometer.isDistanceAvailable() else { return nil }
        switch CMPedometer.authorizationStatus() {
        case .denied, .restricted: return nil
        default: break
        }
        let start = Date(timeIntervalSince1970: TimeInterval(fromSec))
        let end = Date(timeIntervalSince1970: TimeInterval(toSec))
        return await withCheckedContinuation { (cont: CheckedContinuation<Double?, Never>) in
            pedometer.queryPedometerData(from: start, to: end) { data, _ in
                cont.resume(returning: data?.distance?.doubleValue)
            }
        }
    }
    #else
    /// macOS has no pedometer — steps come from the strap counter only.
    static func steps(fromSec: Int, toSec: Int) async -> Int? { nil }
    static func distanceM(fromSec: Int, toSec: Int) async -> Double? { nil }
    #endif
}

/// The step count an on-foot workout shows, and where it came from. One resolver, so the tile, the cadence
/// and the sections cannot each pick their own source.
struct WorkoutStepReadout: Equatable {
    let count: Int
    let fromStrap: Bool
    /// The count is below what walking can produce, so it is shown with a warning and nothing is built on it.
    let tooLow: Bool

    /// Steps a minute under which a walk or run was not counted properly. A slow walk is about 80, and a
    /// strap on a hand that holds a treadmill rail reads 20 to 40.
    static let lowestBelievablePerMinute = 50.0

    /// The higher of the strap's and the phone's counts, the strap's on a tie. Each can only miss steps here:
    /// the strap when the hand is still or the workout has not finished syncing, the phone when it is put
    /// down. nil when neither counted any.
    static func resolve(strap: Int?, phone: Int?, seconds: Double) -> WorkoutStepReadout? {
        let s = max(strap ?? 0, 0), p = max(phone ?? 0, 0)
        let count = max(s, p)
        guard count > 0 else { return nil }
        // Under two minutes, starting and stopping is most of the workout.
        let low = seconds >= 120 && Double(count) / (seconds / 60) < lowestBelievablePerMinute
        return WorkoutStepReadout(count: count, fromStrap: s >= p, tooLow: low)
    }
}
