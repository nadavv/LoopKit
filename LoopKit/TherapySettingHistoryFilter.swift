//
//  TherapySettingHistoryFilter.swift
//  LoopKit
//
//  Copyright © 2026 LoopKit Authors. All rights reserved.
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

    public static func filterToChanges(_ allSettings: [StoredSettings], for therapySetting: TherapySetting) -> [TherapySettingChange] {
        guard !allSettings.isEmpty else { return [] }

        var result: [TherapySettingChange] = []

        for (index, settings) in allSettings.enumerated() {
            if index == 0 {
                result.append(TherapySettingChange(date: settings.date, settings: settings))
                continue
            }

            let moreRecent = allSettings[index - 1]
            if settingChanged(from: moreRecent, to: settings, for: therapySetting) {
                result.append(TherapySettingChange(date: settings.date, settings: settings))
            }
        }

        if result.count == 1 && allSettings.count > 1 {
            let oldest = allSettings.last!
            if settingChanged(from: result[0].settings, to: oldest, for: therapySetting) {
                result.append(TherapySettingChange(date: oldest.date, settings: oldest))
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

    public static func extractRepresentativeValue(from settings: StoredSettings, for therapySetting: TherapySetting) -> Double? {
        switch therapySetting {
        case .basalRate:
            return settings.basalRateSchedule?.total()
        case .carbRatio:
            guard let items = settings.carbRatioSchedule?.items, !items.isEmpty else { return nil }
            return items.map(\.value).reduce(0, +) / Double(items.count)
        case .insulinSensitivity:
            guard let items = settings.insulinSensitivitySchedule?.items, !items.isEmpty else { return nil }
            return items.map(\.value).reduce(0, +) / Double(items.count)
        case .glucoseTargetRange:
            guard let items = settings.glucoseTargetRangeSchedule?.items, !items.isEmpty else { return nil }
            return items.map { ($0.value.minValue + $0.value.maxValue) / 2.0 }.reduce(0, +) / Double(items.count)
        case .suspendThreshold:
            return settings.suspendThreshold?.value
        case .deliveryLimits:
            return settings.maximumBasalRatePerHour
        default:
            return nil
        }
    }
}
