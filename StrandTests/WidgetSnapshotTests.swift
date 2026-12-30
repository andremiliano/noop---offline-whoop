import XCTest

final class WidgetSnapshotTests: XCTestCase {
    func testAltStoreProvisionedGroupWinsOverBuildTimeIdentifier() {
        let configured = "group.com.noopapp.noop.staging"
        let remapped = configured + ".TEAM123456"

        XCTAssertEqual(
            WidgetSnapshot.resolveSuiteName(infoDictionary: [
                "AppGroupIdentifier": configured,
                "ALTAppGroups": [remapped]
            ]),
            remapped
        )
    }

    func testXcodeBuildFallsBackToConfiguredGroup() {
        XCTAssertEqual(
            WidgetSnapshot.resolveSuiteName(infoDictionary: [
                "AppGroupIdentifier": "group.example.noop"
            ]),
            "group.example.noop"
        )
    }

    func testUnrelatedAltStoreGroupsDoNotOverrideConfiguredGroup() {
        XCTAssertEqual(
            WidgetSnapshot.resolveSuiteName(infoDictionary: [
                "AppGroupIdentifier": "group.example.noop",
                "ALTAppGroups": [
                    "group.example.first",
                    "group.example.second"
                ]
            ]),
            "group.example.noop"
        )
    }

    func testSingleProvisionedGroupIsUsableWithoutConfiguredIdentifier() {
        XCTAssertEqual(
            WidgetSnapshot.resolveSuiteName(infoDictionary: [
                "ALTAppGroups": ["group.example.noop.TEAM123456"]
            ]),
            "group.example.noop.TEAM123456"
        )
    }

    func testRuntimeUnavailableSnapshotContainsNoDemoValues() {
        let snapshot = WidgetSnapshot.unavailable

        XCTAssertNil(snapshot.recovery)
        XCTAssertNil(snapshot.bpm)
        XCTAssertNil(snapshot.batteryPct)
        XCTAssertFalse(snapshot.bonded)
    }

    private func renderedSnapshot(updated: Date = Date(timeIntervalSince1970: 1_700_000_000)) -> WidgetSnapshot {
        WidgetSnapshot(recovery: 72, bpm: 58, batteryPct: 84, bonded: true, updated: updated,
                       effort: 38, rest: 81, hrv: 64, restingHr: 52,
                       effortDisplay: "38", effortWhoop: false)
    }

    func testRenderedContentFirstPublishAlwaysChanges() {
        XCTAssertTrue(WidgetSnapshot.renderedContentChanged(from: nil, to: renderedSnapshot()))
    }

    func testRenderedContentIgnoresTimestampOnlyChange() {
        let previous = renderedSnapshot()
        let next = renderedSnapshot(updated: previous.updated.addingTimeInterval(900))

        XCTAssertFalse(WidgetSnapshot.renderedContentChanged(from: previous, to: next))
    }

    func testRenderedContentDetectsLiveFieldChange() {
        let previous = renderedSnapshot()
        var next = previous
        next.bpm = 59

        XCTAssertTrue(WidgetSnapshot.renderedContentChanged(from: previous, to: next))
    }

    func testRenderedContentDetectsScoreFieldChange() {
        let previous = renderedSnapshot()
        var next = previous
        next.rest = 82

        XCTAssertTrue(WidgetSnapshot.renderedContentChanged(from: previous, to: next))
    }

    func testLiveUpdateReusesSnapshotWithinSameLocalDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let previous = renderedSnapshot(updated: Date(timeIntervalSince1970: 1_700_000_000))
        let oneHourLater = previous.updated.addingTimeInterval(3_600)

        XCTAssertFalse(WidgetSnapshot.liveUpdateRequiresFullBuild(
            previous: previous, now: oneHourLater, calendar: calendar))
    }

    func testLiveUpdateRequiresFullBuildAfterLocalDayRollover() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let previous = renderedSnapshot(updated: Date(timeIntervalSince1970: 1_700_000_000))
        let nextDay = previous.updated.addingTimeInterval(86_400)

        XCTAssertTrue(WidgetSnapshot.liveUpdateRequiresFullBuild(
            previous: previous, now: nextDay, calendar: calendar))
        XCTAssertTrue(WidgetSnapshot.liveUpdateRequiresFullBuild(
            previous: nil, now: nextDay, calendar: calendar))
    }

    /// Yesterday's totals must not sit under a "today" label, nor an old night under "last night".
    func testValuesFromAnotherDayAreNotShown() {
        let saved = Date(timeIntervalSince1970: 1_700_000_000)
        var s = renderedSnapshot(updated: saved)
        s.steps = 9_000
        s.lastNightAsleepMin = 420
        s.lastNightWake = saved.addingTimeInterval(-3_600)
        let soon = s.asShown(at: saved.addingTimeInterval(1))
        XCTAssertEqual(soon.steps, 9_000)
        XCTAssertEqual(soon.effort, 38)
        XCTAssertEqual(soon.lastNightAsleepMin, 420)
        let later = s.asShown(at: saved.addingTimeInterval(86_400))
        XCTAssertNil(later.steps)
        XCTAssertNil(later.effort)
        XCTAssertNil(later.effortDisplay)
        XCTAssertNil(later.lastNightAsleepMin)
        XCTAssertEqual(later.recovery, 72)
    }

    /// The small widgets' own fields each earn a reload, and a snapshot saved before they existed still loads.
    func testSmallWidgetFieldsReloadAndOlderSnapshotsDecode() throws {
        let previous = renderedSnapshot()
        var typical = previous, hrv = previous, rhr = previous, workout = previous
        typical.stepsTypical = 9_000
        hrv.hrvNormal = 60
        rhr.restingHrNormal = 50
        workout.lastWorkout = .init(sport: "Running", start: previous.updated, minutes: 40)
        for next in [typical, hrv, rhr, workout] {
            XCTAssertTrue(WidgetSnapshot.renderedContentChanged(from: previous, to: next))
        }
        var renamed = workout
        renamed.lastWorkout?.sport = "Hyrox"
        XCTAssertTrue(WidgetSnapshot.renderedContentChanged(from: workout, to: renamed))

        let old = #"{"bonded":true,"updated":0,"steps":1200}"#
        let decoded = try JSONDecoder().decode(WidgetSnapshot.self, from: Data(old.utf8))
        XCTAssertEqual(decoded.steps, 1_200)
        XCTAssertNil(decoded.lastWorkout)
        XCTAssertNil(decoded.stepsTypical)
    }
}
