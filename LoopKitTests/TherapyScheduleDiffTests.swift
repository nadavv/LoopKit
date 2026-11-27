//
//  TherapyScheduleDiffTests.swift
//  LoopKitTests
//
//  Copyright © 2026 LoopKit Authors. All rights reserved.
//

import XCTest
import HealthKit
@testable import LoopKit

class TherapyScheduleDiffTests: XCTestCase {

    /// Schedule from (hour, value) pairs.
    private func schedule<T>(_ segments: [(Double, T)]) -> [RepeatingScheduleValue<T>] {
        segments.map { RepeatingScheduleValue(startTime: .hours($0.0), value: $0.1) }
    }

    private func diff(_ old: [(Double, Double)], _ new: [(Double, Double)]) -> [ScheduleSegmentChange<Double>] {
        TherapyScheduleDiff.changes(from: schedule(old), to: schedule(new))
    }

    func testIdentical_noChanges() {
        XCTAssertEqual(diff([(0, 0.8), (6, 1.0)], [(0, 0.8), (6, 1.0)]), [])
    }

    func testValueChanged() {
        XCTAssertEqual(diff([(0, 0.8), (6, 1.0)], [(0, 0.8), (6, 1.05)]),
                       [.changed(at: .hours(6), from: 1.0, to: 1.05)])
    }

    func testSegmentAdded() {
        XCTAssertEqual(diff([(0, 0.8), (6, 1.0)], [(0, 0.8), (6, 1.0), (21, 0.8)]),
                       [.added(at: .hours(21), value: 0.8)])
    }

    func testSegmentRemoved_keepsItsValue() {
        XCTAssertEqual(diff([(0, 0.85), (3, 0.8), (6, 1.0)], [(0, 0.85), (6, 1.0)]),
                       [.removed(at: .hours(3), value: 0.8)])
    }

    func testTimeOnlyChange_isAMove() {
        XCTAssertEqual(diff([(0, 0.8), (9, 1.0), (12, 0.95)], [(0, 0.8), (10, 1.0), (12, 0.95)]),
                       [.moved(from: .hours(9), to: .hours(10), value: 1.0)])
    }

    func testMoveEarlier() {
        XCTAssertEqual(diff([(0, 12), (7, 9), (17, 10)], [(0, 12), (6, 9), (17, 10)]),
                       [.moved(from: .hours(7), to: .hours(6), value: 9)])
    }

    func testMoveAndValueChange_isRemovedPlusAdded() {
        // Different value: not a move, both ends are reported.
        XCTAssertEqual(diff([(0, 0.8), (9, 1.0)], [(0, 0.8), (10, 1.1)]),
                       [.removed(at: .hours(9), value: 1.0), .added(at: .hours(10), value: 1.1)])
    }

    func testSameValueTwice_movePicksNearestSegment() {
        // 09:00 (1.0) removed; 1.0 added at both 10:00 and 15:00. The move is 09 → 10.
        XCTAssertEqual(diff([(0, 0.8), (9, 1.0)], [(0, 0.8), (10, 1.0), (15, 1.0)]),
                       [.moved(from: .hours(9), to: .hours(10), value: 1.0), .added(at: .hours(15), value: 1.0)])
    }

    func testTwoSegmentsWithSameValue_bothMoved() {
        XCTAssertEqual(diff([(0, 0.8), (6, 1.0), (12, 0.9), (18, 1.0)], [(0, 0.8), (7, 1.0), (12, 0.9), (19, 1.0)]),
                       [.moved(from: .hours(6), to: .hours(7), value: 1.0), .moved(from: .hours(18), to: .hours(19), value: 1.0)])
    }

    func testMoveNeverJumpsOverAnUnchangedSegment() {
        // 06:00 removed, 18:00 added with the same value, but the 12:00 segment lies between:
        // that is a removal and an addition, not "moved 06:00 → 18:00".
        XCTAssertEqual(diff([(0, 0.8), (6, 1.0), (12, 0.9)], [(0, 0.8), (12, 0.9), (18, 1.0)]),
                       [.removed(at: .hours(6), value: 1.0), .added(at: .hours(18), value: 1.0)])
    }

    func testSeveralChanges_orderedByTime() {
        let changes = diff([(0, 0.85), (3, 0.75), (6, 1.0), (12, 0.95)],
                           [(0, 0.9), (6, 1.0), (13, 0.95), (21, 0.8)])
        XCTAssertEqual(changes, [
            .changed(at: 0, from: 0.85, to: 0.9),
            .removed(at: .hours(3), value: 0.75),
            .moved(from: .hours(12), to: .hours(13), value: 0.95),
            .added(at: .hours(21), value: 0.8),
        ])
    }

    func testEmptyOld_everythingAdded() {
        XCTAssertEqual(diff([], [(0, 1.0)]), [.added(at: 0, value: 1.0)])
    }

    func testGlucoseRanges() {
        let old = schedule([(0, DoubleRange(minValue: 100, maxValue: 110)), (7, DoubleRange(minValue: 95, maxValue: 105))])
        let new = schedule([(0, DoubleRange(minValue: 100, maxValue: 110)), (8, DoubleRange(minValue: 95, maxValue: 105))])
        XCTAssertEqual(TherapyScheduleDiff.changes(from: old, to: new),
                       [.moved(from: .hours(7), to: .hours(8), value: DoubleRange(minValue: 95, maxValue: 105))])
    }

    func testMmolSchedulesConvertedForDisplay() {
        // mmol/L schedules shown in mg/dL, as the history screen converts them: an
        // unchanged segment stays unchanged and a moved one is still a move.
        let toMgdL = { (mmol: Double) in HKQuantity(unit: .millimolesPerLiter, doubleValue: mmol).doubleValue(for: .milligramsPerDeciliter) }
        let old = schedule([(0.0, toMgdL(5.5)), (6.0, toMgdL(6.0)), (14.0, toMgdL(5.8))])
        let new = schedule([(0.0, toMgdL(5.5)), (7.0, toMgdL(6.0)), (14.0, toMgdL(6.1))])
        XCTAssertEqual(TherapyScheduleDiff.changes(from: old, to: new), [
            .moved(from: .hours(6), to: .hours(7), value: toMgdL(6.0)),
            .changed(at: .hours(14), from: toMgdL(5.8), to: toMgdL(6.1)),
        ])
    }

    #if targetEnvironment(simulator)
    func testSimulatedHistory_containsMovesAddsAndRemoves() {
        let history = TherapySettingsHistorySimulation.history()
        let changes = TherapySettingHistoryFilter.filterToChanges(history, for: .basalRate)
        var kinds = Set<String>()
        for (newer, older) in zip(changes, changes.dropFirst()) {
            guard let new = newer.settings.basalRateSchedule?.items, let old = older.settings.basalRateSchedule?.items else { continue }
            for change in TherapyScheduleDiff.changes(from: old, to: new) {
                switch change {
                case .moved: kinds.insert("moved")
                case .changed: kinds.insert("changed")
                case .added: kinds.insert("added")
                case .removed: kinds.insert("removed")
                }
            }
        }
        XCTAssertEqual(kinds, ["moved", "changed", "added", "removed"])
    }
    #endif
}
