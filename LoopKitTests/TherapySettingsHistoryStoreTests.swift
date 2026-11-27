//
//  TherapySettingsHistoryStoreTests.swift
//  LoopKitTests
//
//  Copyright © 2026 LoopKit Authors. All rights reserved.
//

import XCTest
import HealthKit
@testable import LoopKit

class TherapySettingsHistoryStoreTests: XCTestCase {

    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func daysAgo(_ n: Double) -> Date {
        Date(timeIntervalSinceNow: -n * 24 * 60 * 60)
    }

    private func basal(_ rate: Double, timeZone: TimeZone? = nil) -> BasalRateSchedule? {
        BasalRateSchedule(dailyItems: [RepeatingScheduleValue(startTime: 0, value: rate)], timeZone: timeZone)
    }

    private func settings(_ date: Date, basal rate: Double, maxBolus: Double = 5, timeZone: TimeZone? = nil) -> StoredSettings {
        StoredSettings(date: date, maximumBolus: maxBolus, basalRateSchedule: basal(rate, timeZone: timeZone))
    }

    // MARK: - Recording

    func testRecord_onlyTherapyChangesAreKept() async throws {
        let store = TherapySettingsHistoryStore(directoryURL: directory)
        await store.record(settings(daysAgo(3), basal: 0.8))
        // Same therapy, other fields changed (override, device, notifications): ignored.
        await store.record(StoredSettings(date: daysAgo(2), dosingEnabled: true, maximumBolus: 5, deviceToken: "abc", basalRateSchedule: basal(0.8)))
        await store.record(settings(daysAgo(1), basal: 0.9))

        let entries = try await store.entries()
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries.map { $0.settings.basalRateSchedule?.items.first?.value }, [0.9, 0.8], "Newest first")
    }

    func testRecord_timeZoneOnlyChange_ignored() async throws {
        let store = TherapySettingsHistoryStore(directoryURL: directory)
        await store.record(settings(daysAgo(2), basal: 0.8, timeZone: TimeZone(secondsFromGMT: 7200)))
        await store.record(settings(daysAgo(1), basal: 0.8, timeZone: TimeZone(secondsFromGMT: -18000)))
        let entries = try await store.entries()
        XCTAssertEqual(entries.count, 1)
    }

    func testRecord_outOfOrderArrival_insertedByDate() async throws {
        let store = TherapySettingsHistoryStore(directoryURL: directory)
        await store.record(settings(daysAgo(1), basal: 1.0))
        await store.record(settings(daysAgo(2), basal: 0.9))
        let entries = try await store.entries()
        XCTAssertEqual(entries.map { $0.settings.basalRateSchedule?.items.first?.value }, [1.0, 0.9])
    }

    func testRecord_keepsOnlyTherapyFields() async throws {
        let store = TherapySettingsHistoryStore(directoryURL: directory)
        await store.record(StoredSettings(date: daysAgo(1), maximumBolus: 5, deviceToken: "secret-token", basalRateSchedule: basal(0.8)))
        let entry = try await store.entries().first
        XCTAssertNil(entry?.settings.deviceToken)
        XCTAssertEqual(entry?.settings.maximumBolus, 5)
    }

    // MARK: - Persistence

    func testEntries_persistAcrossInstances() async throws {
        let first = TherapySettingsHistoryStore(directoryURL: directory)
        await first.record(settings(daysAgo(2), basal: 0.8))
        await first.record(settings(daysAgo(1), basal: 0.9))

        let second = TherapySettingsHistoryStore(directoryURL: directory)
        let entries = try await second.entries()
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries.first?.settings.basalRateSchedule?.items.first?.value, 0.9)
    }

    func testCorruptFile_isSetAsideNotOverwritten() async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: directory.appendingPathComponent("TherapySettingsHistory.json"))

        let store = TherapySettingsHistoryStore(directoryURL: directory)
        await store.record(settings(daysAgo(1), basal: 0.8))
        let entries = try await store.entries()
        XCTAssertEqual(entries.count, 1)

        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        XCTAssertTrue(files.contains { $0.contains("corrupt") }, "The unreadable file must be kept for diagnosis")
    }

    // MARK: - Bootstrap

    func testBootstrap_collapsesCachedSnapshotsAndFlagsOldest() async throws {
        let cached = [
            settings(daysAgo(6), basal: 0.8),
            settings(daysAgo(5), basal: 0.8),   // app launch, nothing changed
            settings(daysAgo(4), basal: 0.9),
            settings(daysAgo(1), basal: 0.9),   // pod change, nothing changed
        ]
        let store = TherapySettingsHistoryStore(directoryURL: directory, bootstrapSource: { cached })
        let entries = try await store.entries()

        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries.map(\.date), [cached[2].date, cached[0].date])
        XCTAssertEqual(entries.map(\.isEarliestKnown), [false, true], "The oldest recovered value may predate the cache")
    }

    func testBootstrap_runsOnlyOnce() async throws {
        var calls = 0
        let source: TherapySettingsHistoryStore.SnapshotSource = {
            calls += 1
            return [self.settings(self.daysAgo(3), basal: 0.8)]
        }
        let store = TherapySettingsHistoryStore(directoryURL: directory, bootstrapSource: source)
        async let a = store.entries()
        async let b = store.entries()
        _ = try await (a, b)
        await store.record(settings(daysAgo(1), basal: 0.9))

        let reopened = TherapySettingsHistoryStore(directoryURL: directory, bootstrapSource: source)
        _ = try await reopened.entries()
        XCTAssertEqual(calls, 1)
    }

    func testBootstrap_failingSource_stillRecords() async throws {
        struct Failure: Error {}
        let store = TherapySettingsHistoryStore(directoryURL: directory, bootstrapSource: { throw Failure() })
        await store.record(settings(daysAgo(1), basal: 0.8))
        let entries = try await store.entries()
        XCTAssertEqual(entries.count, 1)
    }

    #if targetEnvironment(simulator)
    func testSimulation_schedulesGainAndLoseSegments() {
        let history = TherapySettingsHistorySimulation.history()
        let changes = TherapySettingHistoryFilter.filterToChanges(history, for: .basalRate)
        let segmentCounts = changes.compactMap { $0.settings.basalRateSchedule?.items.count }
        XCTAssertGreaterThan(Set(segmentCounts).count, 2, "Simulated basal history should include schedules with different numbers of segments")
        for setting in [TherapySetting.carbRatio, .insulinSensitivity, .glucoseTargetRange] {
            let counts = TherapySettingHistoryFilter.filterToChanges(history, for: setting).compactMap { change -> Int? in
                switch setting {
                case .carbRatio: return change.settings.carbRatioSchedule?.items.count
                case .insulinSensitivity: return change.settings.insulinSensitivitySchedule?.items.count
                default: return change.settings.glucoseTargetRangeSchedule?.items.count
                }
            }
            XCTAssertGreaterThan(Set(counts).count, 1, "\(setting) should gain or lose segments")
        }
    }
    #endif

    func testBootstrap_simulatedHistory_placedBeforeRealSnapshots() async throws {
        let real = [
            StoredSettings(date: daysAgo(2)),                 // onboarding, no therapy yet
            settings(daysAgo(1), basal: 1.2),
        ]
        let simulated = [
            settings(daysAgo(30), basal: 0.7),
            settings(daysAgo(20), basal: 0.8),
            settings(daysAgo(0.5), basal: 0.9),               // newer than real data: dropped
        ]
        let store = TherapySettingsHistoryStore(directoryURL: directory, bootstrapSource: { real }, simulatedHistory: { simulated })
        let entries = try await store.entries()

        XCTAssertEqual(entries.map { $0.settings.basalRateSchedule?.items.first?.value }, [1.2, 0.8, 0.7])
        XCTAssertFalse(entries.contains { $0.settings.basalRateSchedule == nil }, "Pre-onboarding snapshots are not shown between fake and real entries")
    }
}
