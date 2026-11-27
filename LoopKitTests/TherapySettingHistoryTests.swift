//
//  TherapySettingHistoryTests.swift
//  LoopKitTests
//
//  Copyright © 2026 LoopKit Authors. All rights reserved.
//

import XCTest
import HealthKit
@testable import LoopKit

class TherapySettingHistoryFilterTests: XCTestCase {

    // Reader note: `StoredSettings: Equatable` is synthesized over `syncIdentifier: UUID = UUID()`,
    // so two default-constructed `StoredSettings` are never equal. Tests below compare specific
    // schedule fields rather than the full struct on purpose.

    let mgdL = HKUnit(from: "mg/dL")
    // Must carry glucose's molar mass (as the app's `HKUnit.millimolesPerLiter` does);
    // a bare "mmol/L" is not convertible to mg/dL.
    let mmolL = HKUnit.millimolesPerLiter
    let isfUnit = HKUnit(from: "mg/dL").unitDivided(by: .internationalUnit())
    let isfUnitMmol = HKUnit.millimolesPerLiter.unitDivided(by: .internationalUnit())

    func daysAgo(_ n: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: -n, to: Date())!
    }

    // MARK: - Empty Input

    func testFilterToChanges_emptyArray_returnsEmpty() {
        let result = TherapySettingHistoryFilter.filterToChanges([TherapySettingsHistoryEntry](), for: .basalRate)
        XCTAssertTrue(result.isEmpty)
    }

    // MARK: - Single Entry

    func testFilterToChanges_singleEntry_returnsSingleSnapshot() {
        let settings = [StoredSettings(date: daysAgo(0), basalRateSchedule: basalSchedule(0.5))]
        let result = TherapySettingHistoryFilter.filterToChanges(settings, for: .basalRate)
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].date, settings[0].date)
    }

    // MARK: - No Changes (identical entries)

    func testFilterToChanges_identicalEntries_returnsSingleSnapshot() {
        let schedule = basalSchedule(0.8)
        let settings = [
            StoredSettings(date: daysAgo(0), basalRateSchedule: schedule),
            StoredSettings(date: daysAgo(1), basalRateSchedule: schedule),
            StoredSettings(date: daysAgo(2), basalRateSchedule: schedule),
            StoredSettings(date: daysAgo(3), basalRateSchedule: schedule),
        ]
        let result = TherapySettingHistoryFilter.filterToChanges(settings, for: .basalRate)
        XCTAssertEqual(result.count, 1, "Identical entries should collapse to one snapshot")
    }

    // MARK: - Distinct Changes

    func testFilterToChanges_distinctBasalChanges_returnsAllChanges() {
        let settings = [
            StoredSettings(date: daysAgo(0), basalRateSchedule: basalSchedule(0.9)),
            StoredSettings(date: daysAgo(5), basalRateSchedule: basalSchedule(0.8)),
            StoredSettings(date: daysAgo(10), basalRateSchedule: basalSchedule(0.7)),
        ]
        let result = TherapySettingHistoryFilter.filterToChanges(settings, for: .basalRate)
        XCTAssertEqual(result.count, 3)
    }

    func testFilterToChanges_distinctCarbRatioChanges_returnsAllChanges() {
        let settings = [
            StoredSettings(date: daysAgo(0), carbRatioSchedule: carbSchedule(12)),
            StoredSettings(date: daysAgo(5), carbRatioSchedule: carbSchedule(14)),
            StoredSettings(date: daysAgo(10), carbRatioSchedule: carbSchedule(16)),
        ]
        let result = TherapySettingHistoryFilter.filterToChanges(settings, for: .carbRatio)
        XCTAssertEqual(result.count, 3)
    }

    func testFilterToChanges_distinctISFChanges_returnsAllChanges() {
        let settings = [
            StoredSettings(date: daysAgo(0), insulinSensitivitySchedule: isfSchedule(45)),
            StoredSettings(date: daysAgo(5), insulinSensitivitySchedule: isfSchedule(50)),
        ]
        let result = TherapySettingHistoryFilter.filterToChanges(settings, for: .insulinSensitivity)
        XCTAssertEqual(result.count, 2)
    }

    func testFilterToChanges_distinctSuspendThreshold_returnsAllChanges() {
        let settings = [
            StoredSettings(date: daysAgo(0), suspendThreshold: GlucoseThreshold(unit: mgdL, value: 70)),
            StoredSettings(date: daysAgo(5), suspendThreshold: GlucoseThreshold(unit: mgdL, value: 65)),
            StoredSettings(date: daysAgo(10), suspendThreshold: GlucoseThreshold(unit: mgdL, value: 60)),
        ]
        let result = TherapySettingHistoryFilter.filterToChanges(settings, for: .suspendThreshold)
        XCTAssertEqual(result.count, 3)
    }

    func testFilterToChanges_distinctDeliveryLimits_returnsAllChanges() {
        let settings = [
            StoredSettings(date: daysAgo(0), maximumBasalRatePerHour: 5.0, maximumBolus: 10.0),
            StoredSettings(date: daysAgo(5), maximumBasalRatePerHour: 4.0, maximumBolus: 10.0),
            StoredSettings(date: daysAgo(10), maximumBasalRatePerHour: 4.0, maximumBolus: 8.0),
        ]
        let result = TherapySettingHistoryFilter.filterToChanges(settings, for: .deliveryLimits)
        XCTAssertEqual(result.count, 3)
    }

    func testFilterToChanges_distinctInsulinModel_returnsAllChanges() {
        let settings = [
            StoredSettings(date: daysAgo(0), defaultRapidActingModel: rapidAdultModel),
            StoredSettings(date: daysAgo(5), defaultRapidActingModel: rapidChildModel),
        ]
        let result = TherapySettingHistoryFilter.filterToChanges(settings, for: .insulinModel)
        XCTAssertEqual(result.count, 2)
    }

    // MARK: - Mixed Changed and Unchanged

    func testFilterToChanges_mixedChanges_filtersCorrectly() {
        let schedule1 = basalSchedule(0.8)
        let schedule2 = basalSchedule(0.9)
        let settings = [
            StoredSettings(date: daysAgo(0), basalRateSchedule: schedule2),
            StoredSettings(date: daysAgo(2), basalRateSchedule: schedule2),
            StoredSettings(date: daysAgo(5), basalRateSchedule: schedule1),
            StoredSettings(date: daysAgo(7), basalRateSchedule: schedule1),
            StoredSettings(date: daysAgo(10), basalRateSchedule: schedule1),
        ]
        let result = TherapySettingHistoryFilter.filterToChanges(settings, for: .basalRate)
        XCTAssertEqual(result.count, 2, "Should have current (0.9) and the first different one (0.8)")
    }

    // MARK: - Cross-Setting Independence

    func testFilterToChanges_changingDifferentSetting_notDetected() {
        let settings = [
            StoredSettings(date: daysAgo(0), suspendThreshold: GlucoseThreshold(unit: mgdL, value: 70), basalRateSchedule: basalSchedule(0.8)),
            StoredSettings(date: daysAgo(5), suspendThreshold: GlucoseThreshold(unit: mgdL, value: 65), basalRateSchedule: basalSchedule(0.8)),
        ]
        let basalResult = TherapySettingHistoryFilter.filterToChanges(settings, for: .basalRate)
        XCTAssertEqual(basalResult.count, 1, "Basal unchanged, should be 1")

        let thresholdResult = TherapySettingHistoryFilter.filterToChanges(settings, for: .suspendThreshold)
        XCTAssertEqual(thresholdResult.count, 2, "Threshold changed, should be 2")
    }

    // MARK: - Nil Values

    func testFilterToChanges_snapshotsBeforeFirstConfigured_areDropped() {
        let settings = [
            StoredSettings(date: daysAgo(0), basalRateSchedule: basalSchedule(0.8)),
            StoredSettings(date: daysAgo(5), basalRateSchedule: nil),
        ]
        let result = TherapySettingHistoryFilter.filterToChanges(settings, for: .basalRate)
        XCTAssertEqual(result.count, 1, "A snapshot from before the setting was configured is not a change")
        XCTAssertEqual(result.first?.settings.basalRateSchedule, basalSchedule(0.8))
    }

    func testFilterToChanges_onboardingSnapshots_onlyRealChangesRemain() {
        // Mirrors a fresh install: empty snapshots from onboarding, then the value is set and later edited.
        let settings = [
            StoredSettings(date: daysAgo(0), basalRateSchedule: basalSchedule(1.0)),
            StoredSettings(date: daysAgo(1), basalRateSchedule: basalSchedule(1.2)),
            StoredSettings(date: daysAgo(2), basalRateSchedule: basalSchedule(1.2)),
            StoredSettings(date: daysAgo(3), basalRateSchedule: nil),
            StoredSettings(date: daysAgo(4), basalRateSchedule: nil),
        ]
        let result = TherapySettingHistoryFilter.filterToChanges(settings, for: .basalRate)
        XCTAssertEqual(result.count, 2)
        XCTAssertTrue(result.allSatisfy { $0.settings.basalRateSchedule != nil }, "No empty entries should be shown")
    }

    func testFilterToChanges_nilBetweenValues_stillDetected() {
        // A gap after the setting was first configured is real history and must be kept.
        let settings = [
            StoredSettings(date: daysAgo(0), basalRateSchedule: basalSchedule(0.8)),
            StoredSettings(date: daysAgo(5), basalRateSchedule: nil),
            StoredSettings(date: daysAgo(10), basalRateSchedule: basalSchedule(0.6)),
        ]
        let result = TherapySettingHistoryFilter.filterToChanges(settings, for: .basalRate)
        XCTAssertEqual(result.count, 3)
    }

    func testHasValue_deliveryLimits_eitherFieldCounts() {
        XCTAssertTrue(TherapySettingHistoryFilter.hasValue(StoredSettings(maximumBolus: 5), for: .deliveryLimits))
        XCTAssertTrue(TherapySettingHistoryFilter.hasValue(StoredSettings(maximumBasalRatePerHour: 3), for: .deliveryLimits))
        XCTAssertFalse(TherapySettingHistoryFilter.hasValue(StoredSettings(), for: .deliveryLimits))
    }

    func testFilterToChanges_valueToNil_detectedAsChange() {
        let settings = [
            StoredSettings(date: daysAgo(0), basalRateSchedule: nil),
            StoredSettings(date: daysAgo(5), basalRateSchedule: basalSchedule(0.8)),
        ]
        let result = TherapySettingHistoryFilter.filterToChanges(settings, for: .basalRate)
        XCTAssertEqual(result.count, 2)
    }

    func testFilterToChanges_allNil_returnsSingleSnapshot() {
        let settings = [
            StoredSettings(date: daysAgo(0)),
            StoredSettings(date: daysAgo(5)),
            StoredSettings(date: daysAgo(10)),
        ]
        let result = TherapySettingHistoryFilter.filterToChanges(settings, for: .basalRate)
        XCTAssertEqual(result.count, 1, "All nil should collapse to single entry")
    }

    // MARK: - Rapid Successive Changes (same day)

    func testFilterToChanges_rapidSuccessiveChanges_eachDetected() {
        let now = Date()
        let settings = [
            StoredSettings(date: now, basalRateSchedule: basalSchedule(1.0)),
            StoredSettings(date: now.addingTimeInterval(-3600), basalRateSchedule: basalSchedule(0.9)),
            StoredSettings(date: now.addingTimeInterval(-7200), basalRateSchedule: basalSchedule(0.8)),
            StoredSettings(date: now.addingTimeInterval(-10800), basalRateSchedule: basalSchedule(0.7)),
        ]
        let result = TherapySettingHistoryFilter.filterToChanges(settings, for: .basalRate)
        XCTAssertEqual(result.count, 4, "Each hourly change should be detected")
    }

    // MARK: - Large Dataset Performance

    func testFilterToChanges_largeDataset_completesQuickly() {
        var settings: [StoredSettings] = []
        for i in 0..<500 {
            let rate = 0.5 + Double(i % 10) * 0.1
            settings.append(StoredSettings(
                date: daysAgo(i),
                basalRateSchedule: basalSchedule(rate)
            ))
        }

        measure {
            _ = TherapySettingHistoryFilter.filterToChanges(settings, for: .basalRate)
        }
    }

    // MARK: - settingChanged for Each TherapySetting Type

    func testSettingChanged_basalRate() {
        let a = StoredSettings(basalRateSchedule: basalSchedule(0.8))
        let b = StoredSettings(basalRateSchedule: basalSchedule(0.9))
        XCTAssertTrue(TherapySettingHistoryFilter.settingChanged(from: a, to: b, for: .basalRate))
        XCTAssertFalse(TherapySettingHistoryFilter.settingChanged(from: a, to: a, for: .basalRate))
    }

    func testSettingChanged_carbRatio() {
        let a = StoredSettings(carbRatioSchedule: carbSchedule(12))
        let b = StoredSettings(carbRatioSchedule: carbSchedule(14))
        XCTAssertTrue(TherapySettingHistoryFilter.settingChanged(from: a, to: b, for: .carbRatio))
        XCTAssertFalse(TherapySettingHistoryFilter.settingChanged(from: a, to: a, for: .carbRatio))
    }

    func testSettingChanged_insulinSensitivity() {
        let a = StoredSettings(insulinSensitivitySchedule: isfSchedule(45))
        let b = StoredSettings(insulinSensitivitySchedule: isfSchedule(50))
        XCTAssertTrue(TherapySettingHistoryFilter.settingChanged(from: a, to: b, for: .insulinSensitivity))
        XCTAssertFalse(TherapySettingHistoryFilter.settingChanged(from: a, to: a, for: .insulinSensitivity))
    }

    func testSettingChanged_glucoseTargetRange() {
        let a = StoredSettings(glucoseTargetRangeSchedule: glucoseSchedule(low: 100, high: 110))
        let b = StoredSettings(glucoseTargetRangeSchedule: glucoseSchedule(low: 95, high: 105))
        XCTAssertTrue(TherapySettingHistoryFilter.settingChanged(from: a, to: b, for: .glucoseTargetRange))
        XCTAssertFalse(TherapySettingHistoryFilter.settingChanged(from: a, to: a, for: .glucoseTargetRange))
    }

    func testSettingChanged_suspendThreshold() {
        let a = StoredSettings(suspendThreshold: GlucoseThreshold(unit: mgdL, value: 70))
        let b = StoredSettings(suspendThreshold: GlucoseThreshold(unit: mgdL, value: 65))
        XCTAssertTrue(TherapySettingHistoryFilter.settingChanged(from: a, to: b, for: .suspendThreshold))
        XCTAssertFalse(TherapySettingHistoryFilter.settingChanged(from: a, to: a, for: .suspendThreshold))
    }

    func testSettingChanged_deliveryLimits_maxBasal() {
        let a = StoredSettings(maximumBasalRatePerHour: 4.0, maximumBolus: 10.0)
        let b = StoredSettings(maximumBasalRatePerHour: 5.0, maximumBolus: 10.0)
        XCTAssertTrue(TherapySettingHistoryFilter.settingChanged(from: a, to: b, for: .deliveryLimits))
    }

    func testSettingChanged_deliveryLimits_maxBolus() {
        let a = StoredSettings(maximumBasalRatePerHour: 4.0, maximumBolus: 10.0)
        let b = StoredSettings(maximumBasalRatePerHour: 4.0, maximumBolus: 8.0)
        XCTAssertTrue(TherapySettingHistoryFilter.settingChanged(from: a, to: b, for: .deliveryLimits))
    }

    func testSettingChanged_deliveryLimits_bothSame() {
        let a = StoredSettings(maximumBasalRatePerHour: 4.0, maximumBolus: 10.0)
        XCTAssertFalse(TherapySettingHistoryFilter.settingChanged(from: a, to: a, for: .deliveryLimits))
    }

    func testSettingChanged_insulinModel() {
        let a = StoredSettings(defaultRapidActingModel: rapidAdultModel)
        let b = StoredSettings(defaultRapidActingModel: rapidChildModel)
        XCTAssertTrue(TherapySettingHistoryFilter.settingChanged(from: a, to: b, for: .insulinModel))
        XCTAssertFalse(TherapySettingHistoryFilter.settingChanged(from: a, to: a, for: .insulinModel))
    }

    func testSettingChanged_preMealOverride() {
        let range1 = HKQuantity(unit: mgdL, doubleValue: 80)...HKQuantity(unit: mgdL, doubleValue: 90)
        let range2 = HKQuantity(unit: mgdL, doubleValue: 75)...HKQuantity(unit: mgdL, doubleValue: 85)
        let a = StoredSettings(preMealTargetRange: range1)
        let b = StoredSettings(preMealTargetRange: range2)
        XCTAssertTrue(TherapySettingHistoryFilter.settingChanged(from: a, to: b, for: .preMealCorrectionRangeOverride))
        XCTAssertFalse(TherapySettingHistoryFilter.settingChanged(from: a, to: a, for: .preMealCorrectionRangeOverride))
    }

    func testSettingChanged_workoutOverride() {
        let range1 = HKQuantity(unit: mgdL, doubleValue: 140)...HKQuantity(unit: mgdL, doubleValue: 160)
        let range2 = HKQuantity(unit: mgdL, doubleValue: 130)...HKQuantity(unit: mgdL, doubleValue: 150)
        let a = StoredSettings(workoutTargetRange: range1)
        let b = StoredSettings(workoutTargetRange: range2)
        XCTAssertTrue(TherapySettingHistoryFilter.settingChanged(from: a, to: b, for: .workoutCorrectionRangeOverride))
        XCTAssertFalse(TherapySettingHistoryFilter.settingChanged(from: a, to: a, for: .workoutCorrectionRangeOverride))
    }

    func testSettingChanged_none_alwaysFalse() {
        let a = StoredSettings(basalRateSchedule: basalSchedule(0.8))
        let b = StoredSettings(basalRateSchedule: basalSchedule(0.9))
        XCTAssertFalse(TherapySettingHistoryFilter.settingChanged(from: a, to: b, for: .none))
    }

    // MARK: - Date Ordering

    func testFilterToChanges_preservesNewestFirstOrdering() {
        let settings = [
            StoredSettings(date: daysAgo(0), basalRateSchedule: basalSchedule(1.0)),
            StoredSettings(date: daysAgo(5), basalRateSchedule: basalSchedule(0.8)),
            StoredSettings(date: daysAgo(10), basalRateSchedule: basalSchedule(0.6)),
        ]
        let result = TherapySettingHistoryFilter.filterToChanges(settings, for: .basalRate)
        XCTAssertEqual(result.count, 3)
        XCTAssertTrue(result[0].date > result[1].date)
        XCTAssertTrue(result[1].date > result[2].date)
    }

    // MARK: - Two Entries Where Only First Differs From Second

    func testFilterToChanges_twoIdenticalFollowedByDifferent_findsOldest() {
        let settings = [
            StoredSettings(date: daysAgo(0), basalRateSchedule: basalSchedule(0.8)),
            StoredSettings(date: daysAgo(5), basalRateSchedule: basalSchedule(0.8)),
            StoredSettings(date: daysAgo(10), basalRateSchedule: basalSchedule(0.6)),
        ]
        let result = TherapySettingHistoryFilter.filterToChanges(settings, for: .basalRate)
        XCTAssertEqual(result.count, 2)
        // Each value is dated when it was first recorded, not when it was last seen.
        XCTAssertEqual(result[0].date, settings[1].date, "0.8 took effect 5 days ago")
        XCTAssertEqual(result[1].date, settings[2].date)
    }

    func testFilterToChanges_unrelatedSnapshots_doNotMoveDates() {
        // Basal set 20 days ago; later snapshots changed only other settings (e.g. app
        // launches, pod changes, carb ratio edits).
        let settings = [
            StoredSettings(date: daysAgo(0), basalRateSchedule: basalSchedule(0.8), carbRatioSchedule: carbSchedule(9)),
            StoredSettings(date: daysAgo(3), basalRateSchedule: basalSchedule(0.8), carbRatioSchedule: carbSchedule(10)),
            StoredSettings(date: daysAgo(20), basalRateSchedule: basalSchedule(0.8), carbRatioSchedule: carbSchedule(10)),
            StoredSettings(date: daysAgo(30), basalRateSchedule: basalSchedule(0.6), carbRatioSchedule: carbSchedule(10)),
        ]
        let basal = TherapySettingHistoryFilter.filterToChanges(settings, for: .basalRate)
        XCTAssertEqual(basal.map(\.date), [settings[2].date, settings[3].date])
        let carbRatio = TherapySettingHistoryFilter.filterToChanges(settings, for: .carbRatio)
        XCTAssertEqual(carbRatio.map(\.date), [settings[0].date, settings[3].date])
    }

    func testFilterToChanges_earliestKnownFlag_comesFromOldestEntryOfRun() {
        let entries = [
            TherapySettingsHistoryEntry(settings: StoredSettings(date: daysAgo(0), basalRateSchedule: basalSchedule(0.9))),
            TherapySettingsHistoryEntry(settings: StoredSettings(date: daysAgo(2), basalRateSchedule: basalSchedule(0.8))),
            TherapySettingsHistoryEntry(settings: StoredSettings(date: daysAgo(6), basalRateSchedule: basalSchedule(0.8)), isEarliestKnown: true),
        ]
        let result = TherapySettingHistoryFilter.filterToChanges(entries, for: .basalRate)
        XCTAssertEqual(result.map(\.isEarliestKnown), [false, true])
        XCTAssertEqual(result[1].date, entries[2].date)
    }

    // MARK: - Time Zones

    func testSettingChanged_timeZoneOnly_notAChange() {
        let items = [RepeatingScheduleValue(startTime: 0, value: 0.8)]
        let home = BasalRateSchedule(dailyItems: items, timeZone: TimeZone(secondsFromGMT: 7200))
        let travel = BasalRateSchedule(dailyItems: items, timeZone: TimeZone(secondsFromGMT: -18000))
        XCTAssertFalse(TherapySettingHistoryFilter.settingChanged(from: StoredSettings(basalRateSchedule: home),
                                                                  to: StoredSettings(basalRateSchedule: travel), for: .basalRate))

        let carbHome = CarbRatioSchedule(unit: .gram(), dailyItems: [RepeatingScheduleValue(startTime: 0, value: 10)], timeZone: TimeZone(secondsFromGMT: 7200))
        let carbTravel = CarbRatioSchedule(unit: .gram(), dailyItems: [RepeatingScheduleValue(startTime: 0, value: 10)], timeZone: TimeZone(secondsFromGMT: -18000))
        XCTAssertFalse(TherapySettingHistoryFilter.settingChanged(from: StoredSettings(carbRatioSchedule: carbHome),
                                                                  to: StoredSettings(carbRatioSchedule: carbTravel), for: .carbRatio))
    }

    // MARK: - Schedule Entry Count Changes

    func testSettingChanged_basalScheduleEntryCountChange_detected() {
        let schedule1 = BasalRateSchedule(dailyItems: [
            RepeatingScheduleValue(startTime: 0, value: 0.8),
        ])
        let schedule2 = BasalRateSchedule(dailyItems: [
            RepeatingScheduleValue(startTime: 0, value: 0.8),
            RepeatingScheduleValue(startTime: 43200, value: 0.9),
        ])
        let a = StoredSettings(basalRateSchedule: schedule1)
        let b = StoredSettings(basalRateSchedule: schedule2)
        XCTAssertTrue(TherapySettingHistoryFilter.settingChanged(from: a, to: b, for: .basalRate))
    }

    // MARK: - Helpers

    private func basalSchedule(_ rate: Double) -> BasalRateSchedule? {
        BasalRateSchedule(dailyItems: [
            RepeatingScheduleValue(startTime: 0, value: rate),
            RepeatingScheduleValue(startTime: 43200, value: rate + 0.1),
        ])
    }

    private func carbSchedule(_ ratio: Double) -> CarbRatioSchedule? {
        CarbRatioSchedule(unit: .gram(), dailyItems: [
            RepeatingScheduleValue(startTime: 0, value: ratio),
        ])
    }

    private func isfSchedule(_ sensitivity: Double) -> InsulinSensitivitySchedule? {
        InsulinSensitivitySchedule(unit: isfUnit, dailyItems: [
            RepeatingScheduleValue(startTime: 0, value: sensitivity),
        ])
    }

    private func glucoseSchedule(low: Double, high: Double) -> GlucoseRangeSchedule? {
        GlucoseRangeSchedule(unit: mgdL, dailyItems: [
            RepeatingScheduleValue(startTime: 0, value: DoubleRange(minValue: low, maxValue: high)),
        ])
    }

    private var rapidAdultModel: StoredInsulinModel {
        StoredInsulinModel(modelType: .rapidAdult, delay: 600, actionDuration: 21600, peakActivity: 10800)
    }

    private var rapidChildModel: StoredInsulinModel {
        StoredInsulinModel(modelType: .rapidChild, delay: 600, actionDuration: 21600, peakActivity: 10800)
    }

}

// MARK: - Insulin sensitivity units

class InsulinSensitivityHistoryUnitTests: XCTestCase {

    private func schedule(unit: HKUnit, _ values: [(Double, Double)]) -> InsulinSensitivitySchedule {
        InsulinSensitivitySchedule(unit: unit, dailyItems: values.map { RepeatingScheduleValue(startTime: .hours($0.0), value: $0.1) })!
    }

    func testStoredGlucoseUnit_mgdL_shownAsIs() {
        // This is how Loop stores it on a real phone (see the Insulin Sensitivities editor).
        let isf = schedule(unit: .milligramsPerDeciliter, [(0, 50), (6, 45)])
        let items = TherapySettingHistoryFilter.insulinSensitivityItems(isf, in: .milligramsPerDeciliter)
        XCTAssertEqual(items.map(\.startTime), [0, .hours(6)])
        XCTAssertEqual(items.map(\.value), [50, 45])
    }

    func testPerInsulinUnitForm_accepted() {
        let isf = schedule(unit: HKUnit.milligramsPerDeciliter.unitDivided(by: .internationalUnit()), [(0, 50)])
        XCTAssertEqual(TherapySettingHistoryFilter.insulinSensitivityItems(isf, in: .milligramsPerDeciliter).map(\.value), [50])
    }

    func testMmolSchedule_shownInMgdL() {
        let isf = schedule(unit: .millimolesPerLiter, [(0, 2.5)])
        let value = TherapySettingHistoryFilter.insulinSensitivityItems(isf, in: .milligramsPerDeciliter).first?.value
        XCTAssertEqual(value ?? 0, 45.04, accuracy: 0.1)
    }

    func testMgdLSchedule_shownInMmol() {
        let isf = schedule(unit: .milligramsPerDeciliter, [(0, 45)])
        let value = TherapySettingHistoryFilter.insulinSensitivityItems(isf, in: .millimolesPerLiter).first?.value
        XCTAssertEqual(value ?? 0, 2.5, accuracy: 0.01)
    }

    func testIncompatibleUnit_dropsValuesWithoutCrashing() {
        let isf = schedule(unit: .gram(), [(0, 10)])
        XCTAssertEqual(TherapySettingHistoryFilter.insulinSensitivityItems(isf, in: .milligramsPerDeciliter).count, 0)
    }

    func testRealStoredSchedules_produceTimelineChanges() {
        let old = schedule(unit: .milligramsPerDeciliter, [(0, 50), (6, 45)])
        let new = schedule(unit: .milligramsPerDeciliter, [(0, 50), (7, 45), (20, 52)])
        let changes = TherapyScheduleDiff.changes(from: TherapySettingHistoryFilter.insulinSensitivityItems(old, in: .milligramsPerDeciliter),
                                                  to: TherapySettingHistoryFilter.insulinSensitivityItems(new, in: .milligramsPerDeciliter))
        XCTAssertEqual(changes, [.moved(from: .hours(6), to: .hours(7), value: 45), .added(at: .hours(20), value: 52)])
    }
}
