import Foundation
import WhoopProtocol

/// What Apple Health holds for one imported workout, read on demand when its page opens: the route
/// (with altitude), the heart rate the watch recorded and its step samples. The workout import keeps only
/// the summary and reads the route once, at the first sync; the watch often writes the route a few
/// minutes later, so a route missing then stayed missing. Reading here fills that in.
struct HealthWorkoutDetail {
    var route: [WorkoutRoutePoint]
    var heartRate: [HRSample]
    /// Step samples as the watch wrote them: each with its own interval.
    var steps: [(start: Int, end: Int, count: Double)]

    /// Whether a workout's heart rate from Health is a recording rather than a summary: a reading at least
    /// every two minutes on average. Garmin Connect sends only the highest and lowest value of a session, and
    /// two points must not stand in for the strap's own trace of it.
    static func isTrace(count: Int, seconds: Int) -> Bool { count >= 3 && count * 120 >= seconds }
}

enum HealthWorkoutDetailSource {
    /// Set by the iOS app (HealthKit); nil elsewhere. Arguments: the workout's start and end.
    @MainActor static var fetch: ((_ startTs: Int, _ endTs: Int) async -> HealthWorkoutDetail?)?
}
