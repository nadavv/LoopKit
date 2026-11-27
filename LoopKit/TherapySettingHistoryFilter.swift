//
//  TherapySettingHistoryFilter.swift
//  LoopKit
//
//  Copyright © 2026 LoopKit Authors. All rights reserved.
//

import Foundation
import HealthKit

/// One distinct value of a single therapy setting, as shown in the history UI.
public struct TherapySettingChange {
    /// When this value took effect: the date of the oldest history entry holding it.
    public let date: Date
    public let settings: StoredSettings
    /// True when the value may have been set before `date`: it was recovered from
    /// Loop's short-lived settings cache, so the real start date is unknown and the
    /// UI should say "on or before".
    public let isEarliestKnown: Bool

    public init(date: Date, settings: StoredSettings, isEarliestKnown: Bool = false) {
        self.date = date
        self.settings = settings
        self.isEarliestKnown = isEarliestKnown
    }
}

public enum TherapySettingHistoryFilter {

    /// Reduces history entries to the distinct values of one therapy setting.
    ///
    /// - Parameters:
    ///   - entries: History entries in any order.
    ///   - therapySetting: The setting whose history is being extracted.
    /// - Returns: One `TherapySettingChange` per run of consecutive entries holding the
    ///   same value, newest-first. Each is dated by the *oldest* entry in its run, i.e.
    ///   when that value was first recorded, not when it was last seen.
    ///
    /// Entries recorded before the setting was first configured (no value yet) are
    /// dropped: they are not a change. A value that is removed later (value → nil) is
    /// real history and is kept.
    public static func filterToChanges(_ entries: [TherapySettingsHistoryEntry], for therapySetting: TherapySetting) -> [TherapySettingChange] {
        var sorted = entries.sorted { $0.date > $1.date }

        if let oldestConfiguredIndex = sorted.lastIndex(where: { hasValue($0.settings, for: therapySetting) }) {
            sorted.removeSubrange(sorted.index(after: oldestConfiguredIndex)...)
        } else if let newest = sorted.first {
            // Never configured: a single entry, so the UI can show "Not set".
            return [TherapySettingChange(date: newest.date, settings: newest.settings, isEarliestKnown: newest.isEarliestKnown)]
        } else {
            return []
        }

        var result: [TherapySettingChange] = []
        var runNewest = sorted[0]
        var runOldest = sorted[0]

        for entry in sorted.dropFirst() {
            if settingChanged(from: runOldest.settings, to: entry.settings, for: therapySetting) {
                result.append(TherapySettingChange(date: runOldest.date, settings: runNewest.settings, isEarliestKnown: runOldest.isEarliestKnown))
                runNewest = entry
            }
            runOldest = entry
        }
        result.append(TherapySettingChange(date: runOldest.date, settings: runNewest.settings, isEarliestKnown: runOldest.isEarliestKnown))

        return result
    }

    /// Convenience for plain snapshots (e.g. tests and previews).
    public static func filterToChanges(_ settings: [StoredSettings], for therapySetting: TherapySetting) -> [TherapySettingChange] {
        filterToChanges(settings.map { TherapySettingsHistoryEntry(settings: $0) }, for: therapySetting)
    }

    /// Whether the snapshot holds a configured value for the given setting.
    public static func hasValue(_ settings: StoredSettings, for therapySetting: TherapySetting) -> Bool {
        switch therapySetting {
        case .basalRate:
            return settings.basalRateSchedule != nil
        case .carbRatio:
            return settings.carbRatioSchedule != nil
        case .insulinSensitivity:
            return settings.insulinSensitivitySchedule != nil
        case .glucoseTargetRange:
            return settings.glucoseTargetRangeSchedule != nil
        case .suspendThreshold:
            return settings.suspendThreshold != nil
        case .deliveryLimits:
            return settings.maximumBasalRatePerHour != nil || settings.maximumBolus != nil
        case .insulinModel:
            return settings.defaultRapidActingModel != nil
        case .preMealCorrectionRangeOverride:
            return settings.preMealTargetRange != nil
        case .workoutCorrectionRangeOverride:
            return settings.workoutTargetRange != nil
        case .none:
            return false
        }
    }

    /// Whether the given setting's value differs between two snapshots.
    ///
    /// Schedules are compared by their unit and items only. A schedule's `timeZone` is
    /// not part of the comparison: travel or a daylight-saving sync changes it without
    /// changing the user's therapy, and must not show up as a change.
    public static func settingChanged(from a: StoredSettings, to b: StoredSettings, for therapySetting: TherapySetting) -> Bool {
        switch therapySetting {
        case .basalRate:
            return a.basalRateSchedule?.items != b.basalRateSchedule?.items
        case .carbRatio:
            return !sameSchedule(a.carbRatioSchedule, b.carbRatioSchedule)
        case .insulinSensitivity:
            return !sameSchedule(a.insulinSensitivitySchedule, b.insulinSensitivitySchedule)
        case .glucoseTargetRange:
            return a.glucoseTargetRangeSchedule?.unit != b.glucoseTargetRangeSchedule?.unit
                || a.glucoseTargetRangeSchedule?.items != b.glucoseTargetRangeSchedule?.items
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

    /// The therapy settings that have a history.
    public static let trackedSettings: [TherapySetting] = [
        .suspendThreshold,
        .glucoseTargetRange,
        .preMealCorrectionRangeOverride,
        .workoutCorrectionRangeOverride,
        .carbRatio,
        .basalRate,
        .deliveryLimits,
        .insulinModel,
        .insulinSensitivity,
    ]

    /// Whether any tracked therapy setting differs between two snapshots.
    public static func anyTherapySettingChanged(from a: StoredSettings, to b: StoredSettings) -> Bool {
        trackedSettings.contains { settingChanged(from: a, to: b, for: $0) }
    }

    private static func sameSchedule(_ a: DailyQuantitySchedule<Double>?, _ b: DailyQuantitySchedule<Double>?) -> Bool {
        a?.unit == b?.unit && a?.items == b?.items
    }

    /// Insulin sensitivity values in `glucoseUnit` (mg/dL or mmol/L), meaning that glucose
    /// change per unit of insulin.
    ///
    /// Loop stores an `InsulinSensitivitySchedule` with only the glucose unit (mg/dL or
    /// mmol/L, see `GlucoseSchedule.swift`), but a schedule built with the full
    /// "glucose per insulin unit" unit is accepted too. Values whose unit can't be
    /// converted are dropped rather than crashing (HealthKit raises on incompatible units).
    public static func insulinSensitivityItems(_ schedule: InsulinSensitivitySchedule, in glucoseUnit: HKUnit) -> [RepeatingScheduleValue<Double>] {
        let perInsulinUnit = HKUnit.internationalUnit()
        let sourceUnit: HKUnit
        if HKQuantity(unit: schedule.unit, doubleValue: 1).is(compatibleWith: glucoseUnit) {
            sourceUnit = schedule.unit
        } else if HKQuantity(unit: schedule.unit, doubleValue: 1).is(compatibleWith: glucoseUnit.unitDivided(by: perInsulinUnit)) {
            // Same quantity per unit of insulin: multiply back out to the plain glucose unit.
            sourceUnit = schedule.unit.unitMultiplied(by: perInsulinUnit)
        } else {
            return []
        }
        return schedule.items.map {
            RepeatingScheduleValue(startTime: $0.startTime, value: HKQuantity(unit: sourceUnit, doubleValue: $0.value).doubleValue(for: glucoseUnit))
        }
    }
}
