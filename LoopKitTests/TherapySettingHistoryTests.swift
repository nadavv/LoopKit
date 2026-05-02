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

    let mgdL = HKUnit(from: "mg/dL")
    let isfUnit = HKUnit(from: "mg/dL").unitDivided(by: .internationalUnit())

    func daysAgo(_ n: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: -n, to: Date())!
    }

    // MARK: - Empty Input

    func testFilterToChanges_emptyArray_returnsEmpty() {
        let result = TherapySettingHistoryFilter.filterToChanges([], for: .basalRate)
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

    func testFilterToChanges_nilToValue_detectedAsChange() {
        let settings = [
            StoredSettings(date: daysAgo(0), basalRateSchedule: basalSchedule(0.8)),
            StoredSettings(date: daysAgo(5), basalRateSchedule: nil),
        ]
        let result = TherapySettingHistoryFilter.filterToChanges(settings, for: .basalRate)
        XCTAssertEqual(result.count, 2, "Going from nil to a value should be detected")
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

    // MARK: - Trend Analysis: Direction Detection

    func testAnalyzeTrend_singleEntry_returnsNil() {
        let changes = [TherapySettingChange(date: daysAgo(0), settings: StoredSettings(basalRateSchedule: basalSchedule(0.8)))]
        let result = TherapySettingHistoryFilter.analyzeTrend(changes, for: .basalRate)
        XCTAssertNil(result, "Need at least 2 data points for a trend")
    }

    func testAnalyzeTrend_empty_returnsNil() {
        let result = TherapySettingHistoryFilter.analyzeTrend([], for: .basalRate)
        XCTAssertNil(result)
    }

    func testAnalyzeTrend_increasingBasal_detectedAsIncreasing() {
        let changes = [
            TherapySettingChange(date: daysAgo(0), settings: StoredSettings(basalRateSchedule: basalSchedule(1.0))),
            TherapySettingChange(date: daysAgo(10), settings: StoredSettings(basalRateSchedule: basalSchedule(0.9))),
            TherapySettingChange(date: daysAgo(20), settings: StoredSettings(basalRateSchedule: basalSchedule(0.8))),
            TherapySettingChange(date: daysAgo(30), settings: StoredSettings(basalRateSchedule: basalSchedule(0.7))),
        ]
        let result = TherapySettingHistoryFilter.analyzeTrend(changes, for: .basalRate)
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.direction, .increasing)
        XCTAssertTrue(result!.percentChange > 0)
    }

    func testAnalyzeTrend_decreasingCarbRatio_detectedAsDecreasing() {
        let changes = [
            TherapySettingChange(date: daysAgo(0), settings: StoredSettings(carbRatioSchedule: carbSchedule(8))),
            TherapySettingChange(date: daysAgo(10), settings: StoredSettings(carbRatioSchedule: carbSchedule(10))),
            TherapySettingChange(date: daysAgo(20), settings: StoredSettings(carbRatioSchedule: carbSchedule(12))),
            TherapySettingChange(date: daysAgo(30), settings: StoredSettings(carbRatioSchedule: carbSchedule(14))),
        ]
        let result = TherapySettingHistoryFilter.analyzeTrend(changes, for: .carbRatio)
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.direction, .decreasing)
        XCTAssertTrue(result!.percentChange < 0)
    }

    func testAnalyzeTrend_stableValues_detectedAsStable() {
        let changes = [
            TherapySettingChange(date: daysAgo(0), settings: StoredSettings(suspendThreshold: GlucoseThreshold(unit: mgdL, value: 70))),
            TherapySettingChange(date: daysAgo(10), settings: StoredSettings(suspendThreshold: GlucoseThreshold(unit: mgdL, value: 70))),
            TherapySettingChange(date: daysAgo(20), settings: StoredSettings(suspendThreshold: GlucoseThreshold(unit: mgdL, value: 70))),
        ]
        let result = TherapySettingHistoryFilter.analyzeTrend(changes, for: .suspendThreshold)
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.direction, .stable)
    }

    func testAnalyzeTrend_fluctuating_detectedAsFluctuating() {
        let changes = [
            TherapySettingChange(date: daysAgo(0), settings: StoredSettings(maximumBasalRatePerHour: 5.0)),
            TherapySettingChange(date: daysAgo(5), settings: StoredSettings(maximumBasalRatePerHour: 3.0)),
            TherapySettingChange(date: daysAgo(10), settings: StoredSettings(maximumBasalRatePerHour: 5.5)),
            TherapySettingChange(date: daysAgo(15), settings: StoredSettings(maximumBasalRatePerHour: 3.0)),
            TherapySettingChange(date: daysAgo(20), settings: StoredSettings(maximumBasalRatePerHour: 4.5)),
        ]
        let result = TherapySettingHistoryFilter.analyzeTrend(changes, for: .deliveryLimits)
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.direction, .fluctuating)
    }

    // MARK: - Trend Analysis: Percent Change

    func testAnalyzeTrend_percentChange_calculatedCorrectly() {
        let changes = [
            TherapySettingChange(date: daysAgo(0), settings: StoredSettings(basalRateSchedule: basalSchedule(1.0))),
            TherapySettingChange(date: daysAgo(30), settings: StoredSettings(basalRateSchedule: basalSchedule(0.5))),
        ]
        let result = TherapySettingHistoryFilter.analyzeTrend(changes, for: .basalRate)
        XCTAssertNotNil(result)
        // total() for basalSchedule(1.0) = 1.0*12 + 1.1*12 = 25.2
        // total() for basalSchedule(0.5) = 0.5*12 + 0.6*12 = 13.2
        // percent = (25.2 - 13.2) / 13.2 * 100 ≈ 90.9%
        XCTAssertTrue(result!.percentChange > 80)
        XCTAssertTrue(result!.percentChange < 100)
    }

    func testAnalyzeTrend_spanDays_calculatedCorrectly() {
        let changes = [
            TherapySettingChange(date: daysAgo(0), settings: StoredSettings(basalRateSchedule: basalSchedule(1.0))),
            TherapySettingChange(date: daysAgo(45), settings: StoredSettings(basalRateSchedule: basalSchedule(0.8))),
        ]
        let result = TherapySettingHistoryFilter.analyzeTrend(changes, for: .basalRate)
        XCTAssertNotNil(result)
        XCTAssertTrue(result!.spanDays >= 44 && result!.spanDays <= 45, "Span should be approximately 45 days")
        XCTAssertEqual(result?.dataPoints, 2)
    }

    // MARK: - Trend Analysis: Representative Value Extraction

    func testExtractRepresentativeValue_basalRate_returnsTotal() {
        let settings = StoredSettings(basalRateSchedule: basalSchedule(1.0))
        let value = TherapySettingHistoryFilter.extractRepresentativeValue(from: settings, for: .basalRate)
        XCTAssertNotNil(value)
        // basalSchedule(1.0) = two items: 0.0->1.0, 43200->1.1
        // total = 1.0 * 12hrs + 1.1 * 12hrs = 25.2
        XCTAssertEqual(value!, 25.2, accuracy: 0.01)
    }

    func testExtractRepresentativeValue_carbRatio_returnsAverage() {
        let schedule = CarbRatioSchedule(unit: .gram(), dailyItems: [
            RepeatingScheduleValue(startTime: 0, value: 10),
            RepeatingScheduleValue(startTime: 43200, value: 14),
        ])
        let settings = StoredSettings(carbRatioSchedule: schedule)
        let value = TherapySettingHistoryFilter.extractRepresentativeValue(from: settings, for: .carbRatio)
        XCTAssertNotNil(value)
        XCTAssertEqual(value!, 12.0, accuracy: 0.01)
    }

    func testExtractRepresentativeValue_suspendThreshold_returnsValue() {
        let settings = StoredSettings(suspendThreshold: GlucoseThreshold(unit: mgdL, value: 70))
        let value = TherapySettingHistoryFilter.extractRepresentativeValue(from: settings, for: .suspendThreshold)
        XCTAssertEqual(value, 70.0)
    }

    func testExtractRepresentativeValue_deliveryLimits_returnsMaxBasal() {
        let settings = StoredSettings(maximumBasalRatePerHour: 5.0, maximumBolus: 10.0)
        let value = TherapySettingHistoryFilter.extractRepresentativeValue(from: settings, for: .deliveryLimits)
        XCTAssertEqual(value, 5.0)
    }

    func testExtractRepresentativeValue_nilSchedule_returnsNil() {
        let settings = StoredSettings()
        XCTAssertNil(TherapySettingHistoryFilter.extractRepresentativeValue(from: settings, for: .basalRate))
        XCTAssertNil(TherapySettingHistoryFilter.extractRepresentativeValue(from: settings, for: .carbRatio))
        XCTAssertNil(TherapySettingHistoryFilter.extractRepresentativeValue(from: settings, for: .suspendThreshold))
    }

    func testExtractRepresentativeValue_insulinModel_returnsNil() {
        let settings = StoredSettings(defaultRapidActingModel: rapidAdultModel)
        let value = TherapySettingHistoryFilter.extractRepresentativeValue(from: settings, for: .insulinModel)
        XCTAssertNil(value, "Insulin model is categorical, not numeric")
    }

    func testAnalyzeTrend_insulinModel_returnsNil() {
        let changes = [
            TherapySettingChange(date: daysAgo(0), settings: StoredSettings(defaultRapidActingModel: rapidAdultModel)),
            TherapySettingChange(date: daysAgo(10), settings: StoredSettings(defaultRapidActingModel: rapidChildModel)),
        ]
        let result = TherapySettingHistoryFilter.analyzeTrend(changes, for: .insulinModel)
        XCTAssertNil(result, "Categorical settings can't have numeric trends")
    }

    // MARK: - Trend Analysis: Glucose Target Range

    func testExtractRepresentativeValue_glucoseTargetRange_returnsAverageMidpoint() {
        let schedule = GlucoseRangeSchedule(unit: mgdL, dailyItems: [
            RepeatingScheduleValue(startTime: 0, value: DoubleRange(minValue: 100, maxValue: 120)),
            RepeatingScheduleValue(startTime: 43200, value: DoubleRange(minValue: 90, maxValue: 110)),
        ])
        let settings = StoredSettings(glucoseTargetRangeSchedule: schedule)
        let value = TherapySettingHistoryFilter.extractRepresentativeValue(from: settings, for: .glucoseTargetRange)
        XCTAssertNotNil(value)
        // midpoints: 110, 100 -> average 105
        XCTAssertEqual(value!, 105.0, accuracy: 0.01)
    }

    func testAnalyzeTrend_tighteningGlucoseRange_detectedAsDecreasing() {
        let changes = [
            TherapySettingChange(date: daysAgo(0), settings: StoredSettings(glucoseTargetRangeSchedule: glucoseSchedule(low: 90, high: 100))),
            TherapySettingChange(date: daysAgo(10), settings: StoredSettings(glucoseTargetRangeSchedule: glucoseSchedule(low: 95, high: 110))),
            TherapySettingChange(date: daysAgo(20), settings: StoredSettings(glucoseTargetRangeSchedule: glucoseSchedule(low: 100, high: 120))),
        ]
        let result = TherapySettingHistoryFilter.analyzeTrend(changes, for: .glucoseTargetRange)
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.direction, .decreasing)
    }
}
