import XCTest
import WhoopStore
@testable import Strand

/// The one-shot that puts NOOP's own older Rest scores on the current formula.
@MainActor
final class RestRescoreTests: XCTestCase {
    func testOldComputedRestIsRestatedOnceAndImportedScoresAreLeftAlone() async throws {
        let key = IntelligenceEngine.restRescoreFlagKey, saved = UserDefaults.standard.object(forKey: key)
        UserDefaults.standard.removeObject(forKey: key)
        defer { UserDefaults.standard.set(saved, forKey: key) }

        let store = try await WhoopStore.inMemory()
        func night(_ day: String) -> DailyMetric {
            DailyMetric(day: day, totalSleepMin: 240, efficiency: 0.95, deepMin: 60, remMin: 60, lightMin: 120,
                        disturbances: nil, restingHr: 50, avgHrv: 60, recovery: nil, strain: nil,
                        exerciseCount: nil, steps: nil)
        }
        let old = MetricPoint(day: "2025-03-01", key: "sleep_performance", value: 69)
        for id in ["my-whoop", "my-whoop-noop"] {
            _ = try await store.upsertDailyMetrics([night("2025-03-01"), night("2025-03-02")], deviceId: id)
            _ = try await store.upsertMetricSeries([old], deviceId: id)
        }
        let repo = Repository(deviceId: "my-whoop")
        repo.setStoreForTesting(store)
        let engine = IntelligenceEngine(repo: repo, profile: ProfileStore(), deviceId: "my-whoop")
        func rest(_ id: String) async throws -> [MetricPoint] {
            try await store.metricSeries(deviceId: id, key: "sleep_performance", from: "2025-01-01", to: "2025-12-31")
        }

        await engine.runRestRescoreIfNeeded()
        let computed = try await rest("my-whoop-noop"), imported = try await rest("my-whoop")
        XCTAssertEqual(computed.map(\.day), ["2025-03-01"], "no score is invented for a night that had none")
        XCTAssertEqual(computed.first?.value ?? 0, 47, accuracy: 0.01)
        XCTAssertEqual(imported.map(\.value), [69], "WHOOP's own score is not ours to change")

        _ = try await store.upsertMetricSeries([old], deviceId: "my-whoop-noop")
        await engine.runRestRescoreIfNeeded()
        let again = try await rest("my-whoop-noop")
        XCTAssertEqual(again.map(\.value), [69], "runs once")
    }
}
