//
//  TherapySettingHistoryFilter.swift
//  LoopKit
//
//  Copyright © 2026 LoopKit Authors. All rights reserved.
//
//  Canonical units for representative values
//  -----------------------------------------
//  `extractRepresentativeValue` returns a `Double` whose unit is fixed by the
//  `TherapySetting`, regardless of how the value was stored on disk. This lets
//  trend math (averages, percent change) compare snapshots that were captured
//  while the user's display preference was different (e.g. one saved as mmol/L,
//  another as mg/dL). All glucose-related values are canonicalized to mg/dL
//  (matching `StoredSettings.codingGlucoseUnit`):
//
//    - .suspendThreshold      → mg/dL
//    - .glucoseTargetRange    → mg/dL (midpoint of the range)
//    - .insulinSensitivity    → mg/dL/U
//    - .basalRate             → U/day (total daily basal)
//    - .carbRatio             → g/U   (average across the schedule)
//    - .deliveryLimits        → U/hr  (maximum basal rate per hour)
//
//  The view layer (see `TherapySettingHistoryView.formatTrendValue`) relies on
//  this contract to know what unit to format from. Keep them in sync.
//

import Foundation
import HealthKit

public struct TherapySettingChange {
    public let date: Date
    public let settings: StoredSettings

    public init(date: Date, settings: StoredSettings) {
        self.date = date
        self.settings = settings
    }
}

public enum TrendDirection: String {
    case increasing
    case decreasing
    case stable
    case fluctuating
}

public struct TrendAnalysis {
    public let direction: TrendDirection
    public let percentChange: Double
    public let oldestValue: Double
    public let newestValue: Double
    public let dataPoints: Int
    public let spanDays: Int

    public init(direction: TrendDirection, percentChange: Double, oldestValue: Double, newestValue: Double, dataPoints: Int, spanDays: Int) {
        self.direction = direction
        self.percentChange = percentChange
        self.oldestValue = oldestValue
        self.newestValue = newestValue
        self.dataPoints = dataPoints
        self.spanDays = spanDays
    }
}

public enum TherapySettingHistoryFilter {

    // MARK: - Filtering

    /// Reduces a sequence of `StoredSettings` snapshots to the points at which the given
    /// `TherapySetting` changed.
    ///
    /// - Parameters:
    ///   - allSettings: Snapshots in any order. The function defensively sorts them
    ///     newest-first internally, so callers do not need to guarantee ordering. (For
    ///     best performance, callers should still pass newest-first when convenient,
    ///     since that avoids a re-sort.)
    ///   - therapySetting: The setting whose change history is being extracted.
    /// - Returns: A list of `TherapySettingChange` values, ordered newest-first. Each
    ///   `.date` is the time at which that distinct value was first observed (i.e. the
    ///   timestamp of the snapshot in which the value differs from the next-newer one).
    ///
    /// The companion trend functions (e.g. `analyzeTrend`) likewise rely on
    /// newest-first ordering — they treat `first` as the newest data point and `last`
    /// as the oldest.
    public static func filterToChanges(_ allSettings: [StoredSettings], for therapySetting: TherapySetting) -> [TherapySettingChange] {
        guard !allSettings.isEmpty else { return [] }

        // Defensively sort newest-first so the rest of this function — and any
        // downstream trend analysis — can rely on the ordering contract regardless
        // of what the caller passed in.
        let sorted = allSettings.sorted { $0.date > $1.date }

        var result: [TherapySettingChange] = []

        for (index, settings) in sorted.enumerated() {
            if index == 0 {
                result.append(TherapySettingChange(date: settings.date, settings: settings))
                continue
            }

            let moreRecent = sorted[index - 1]
            if settingChanged(from: moreRecent, to: settings, for: therapySetting) {
                result.append(TherapySettingChange(date: settings.date, settings: settings))
            }
        }

        return result
    }

    public static func settingChanged(from a: StoredSettings, to b: StoredSettings, for therapySetting: TherapySetting) -> Bool {
        switch therapySetting {
        case .basalRate:
            return a.basalRateSchedule != b.basalRateSchedule
        case .carbRatio:
            return a.carbRatioSchedule != b.carbRatioSchedule
        case .insulinSensitivity:
            return a.insulinSensitivitySchedule != b.insulinSensitivitySchedule
        case .glucoseTargetRange:
            return a.glucoseTargetRangeSchedule != b.glucoseTargetRangeSchedule
        case .suspendThreshold:
            return a.suspendThreshold != b.suspendThreshold
        case .deliveryLimits:
            return a.maximumBasalRatePerHour != b.maximumBasalRatePerHour
                || a.maximumBolus != b.maximumBolus
        case .insulinModel:
            return a.defaultRapidActingModel != b.defaultRapidActingModel
        case .preMealCorrectionRangeOverride:
            return a.preMealTargetRange != b.preMealTargetRange
        case .workoutCorrectionRangeOverride:
            return a.workoutTargetRange != b.workoutTargetRange
        case .none:
            return false
        }
    }

    // MARK: - Trend Analysis

    public static func analyzeTrend(_ changes: [TherapySettingChange], for therapySetting: TherapySetting) -> TrendAnalysis? {
        guard changes.count >= 2 else { return nil }

        let dataPoints: [(date: Date, value: Double)] = changes.compactMap { change in
            guard let value = extractRepresentativeValue(from: change.settings, for: therapySetting) else { return nil }
            return (change.date, value)
        }

        guard dataPoints.count >= 2 else { return nil }

        let newest = dataPoints.first!
        let oldest = dataPoints.last!

        let spanDays = max(1, Calendar.current.dateComponents([.day], from: oldest.date, to: newest.date).day ?? 1)

        guard oldest.value != 0 else { return nil }

        // Magnitude floor: tiny non-zero `oldest` values (e.g. a 0.025 U/hr basal
        // bumping to 0.5) produce huge percent changes (1900%+) that read as noise
        // in the trend banner. When the oldest value is below a per-setting
        // epsilon, surface the data points but suppress the misleading percentage.
        if abs(oldest.value) < epsilon(for: therapySetting) {
            return TrendAnalysis(
                direction: .fluctuating,
                percentChange: 0,
                oldestValue: oldest.value,
                newestValue: newest.value,
                dataPoints: dataPoints.count,
                spanDays: spanDays
            )
        }

        let percentChange = ((newest.value - oldest.value) / oldest.value) * 100

        var increases = 0
        var decreases = 0
        for i in 0..<(dataPoints.count - 1) {
            let diff = dataPoints[i].value - dataPoints[i + 1].value
            if diff > 0.001 { increases += 1 }
            else if diff < -0.001 { decreases += 1 }
        }

        let total = increases + decreases
        let direction: TrendDirection
        if total == 0 || abs(percentChange) < 2 {
            direction = .stable
        } else if Double(increases) / Double(total) >= 0.7 {
            direction = .increasing
        } else if Double(decreases) / Double(total) >= 0.7 {
            direction = .decreasing
        } else {
            direction = .fluctuating
        }

        return TrendAnalysis(
            direction: direction,
            percentChange: percentChange,
            oldestValue: oldest.value,
            newestValue: newest.value,
            dataPoints: dataPoints.count,
            spanDays: spanDays
        )
    }

    /// Per-setting magnitude floor below which a percent-change calculation is
    /// considered too noisy to report. Values are expressed in each setting's
    /// canonical trend unit (see file header) — basal in U/day, ISF/threshold/
    /// target in mg/dL, etc.
    private static func epsilon(for therapySetting: TherapySetting) -> Double {
        switch therapySetting {
        case .basalRate:
            // Representative value here is total daily basal (U/day). The spec's
            // 0.05 U/hr floor translates to 0.05 * 24 = 1.2 U/day.
            return 1.2
        case .carbRatio:
            return 1.0
        case .insulinSensitivity:
            return 5.0
        case .glucoseTargetRange:
            return 40.0
        case .suspendThreshold:
            return 40.0
        default:
            return 0.001
        }
    }

    public static func extractRepresentativeValue(from settings: StoredSettings, for therapySetting: TherapySetting) -> Double? {
        switch therapySetting {
        case .basalRate:
            return settings.basalRateSchedule?.total()
        case .carbRatio:
            guard let items = settings.carbRatioSchedule?.items, !items.isEmpty else { return nil }
            return timeWeightedAverage(items: items) { $0 }
        case .insulinSensitivity:
            // Canonicalize to mg/dL/U so trends across snapshots with different
            // stored units compare apples-to-apples.
            guard let schedule = settings.insulinSensitivitySchedule, !schedule.items.isEmpty else { return nil }
            let canonicalISFUnit = HKUnit.milligramsPerDeciliter.unitDivided(by: .internationalUnit())
            let storedUnit = schedule.unit
            return timeWeightedAverage(items: schedule.items) { value in
                HKQuantity(unit: storedUnit, doubleValue: value).doubleValue(for: canonicalISFUnit)
            }
        case .glucoseTargetRange:
            // Canonicalize each endpoint to mg/dL, then time-weighted-average
            // the midpoints across the schedule.
            guard let schedule = settings.glucoseTargetRangeSchedule, !schedule.items.isEmpty else { return nil }
            let storedUnit = schedule.unit
            let canonicalUnit = HKUnit.milligramsPerDeciliter
            return timeWeightedAverage(items: schedule.items) { range in
                let low = HKQuantity(unit: storedUnit, doubleValue: range.minValue).doubleValue(for: canonicalUnit)
                let high = HKQuantity(unit: storedUnit, doubleValue: range.maxValue).doubleValue(for: canonicalUnit)
                return (low + high) / 2.0
            }
        case .suspendThreshold:
            // Canonicalize to mg/dL using the threshold's own stored unit.
            guard let threshold = settings.suspendThreshold else { return nil }
            return HKQuantity(unit: threshold.unit, doubleValue: threshold.value).doubleValue(for: .milligramsPerDeciliter)
        case .deliveryLimits:
            return settings.maximumBasalRatePerHour
        default:
            return nil
        }
    }

    /// Computes a time-weighted average over a daily schedule's items by mapping each
    /// item's value to a `Double` (typically applying a unit canonicalization), then
    /// weighting by the segment's duration. Mirrors the segment-duration math in
    /// `BasalRateSchedule.total()` (gap to the next item's `startTime`, last segment
    /// running to a 24-hour repeat interval — which all `DailyValueSchedule` /
    /// `DailyQuantitySchedule` / `GlucoseRangeSchedule` instances share). Adding or
    /// removing schedule cut-points without changing actual delivery does not move
    /// the reported average.
    private static func timeWeightedAverage<T>(items: [RepeatingScheduleValue<T>], transform: (T) -> Double) -> Double? {
        guard !items.isEmpty else { return nil }
        let repeatInterval: TimeInterval = TimeInterval(hours: 24)
        var weightedSum: Double = 0
        var totalDuration: TimeInterval = 0
        for (index, item) in items.enumerated() {
            let endTime: TimeInterval = index < items.count - 1 ? items[index + 1].startTime : repeatInterval
            let duration = endTime - item.startTime
            guard duration > 0 else { continue }
            weightedSum += transform(item.value) * duration
            totalDuration += duration
        }
        guard totalDuration > 0 else { return nil }
        return weightedSum / totalDuration
    }
}
