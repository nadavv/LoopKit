//
//  TherapySettingsHistorySimulation.swift
//  LoopKit
//
//  Copyright © 2026 LoopKit Authors. All rights reserved.
//

#if targetEnvironment(simulator)
import Foundation
import HealthKit

/// Synthetic therapy settings history for the simulator and SwiftUI previews.
/// Compiled only for the simulator (simulator app and SwiftUI previews); never part of a device build.
public enum TherapySettingsHistorySimulation {

    /// About 30 realistic, individual adjustments spread over roughly 100 days, ending
    /// at least a few days before `endDate`. Each entry makes one change, like a real
    /// titration history: values move, and schedules gain and lose time segments, so
    /// comparisons between schedules with different numbers of rows can be seen.
    /// Glucose values are in mg/dL.
    public static func history(endingBefore endDate: Date = Date()) -> [StoredSettings] {
        var state = State()
        let start = Calendar.current.date(byAdding: .day, value: -100, to: endDate)!
        var snapshots = [state.snapshot(at: start)]

        // Schedules are keyed by start time (hours after midnight): setting a new key adds
        // a segment, setting a key to nil removes one.
        let adjustments: [(day: Int, change: (inout State) -> Void)] = [
            (5, { $0.basal[6] = 1.05 }),                         // morning basal up
            (9, { $0.isf[6] = 42 }),                             // morning ISF stronger
            (14, { $0.carbRatio[6] = 9 }),                       // breakfast ratio
            (18, { $0.basal[3] = 0.8 }),
            (21, { $0.basal[21] = 0.8 }),                        // basal: new 21:00 segment (5 → 6)
            (23, { $0.targets[0] = (105, 115) }),                // night target raised
            (27, { $0.basal = $0.basal.mapValues { $0 + 0.05 } }),
            (31, { $0.suspendThreshold = 75 }),
            (33, { $0.carbRatio[17] = 10 }),                     // carb ratio: new dinner segment (3 → 4)
            (36, { $0.carbRatio[11] = 11 }),
            (40, { $0.maximumBasal = 3.5 }),
            (44, { $0.basal[6] = 1.15 }),
            (47, { $0.isf[20] = 52 }),                           // ISF: new evening segment (3 → 4)
            (49, { $0.isf[0] = 48 }),
            (53, { $0.preMeal = (75, 85) }),
            (56, { $0.targets[22] = (110, 120) }),               // correction range: new 22:00 segment (2 → 3)
            (58, { $0.basal[12] = 1.05 }),
            (60, { $0.basal[3] = nil }),                         // basal: 03:00 merged into midnight (6 → 5)
            (62, { $0.maximumBolus = 10 }),
            (66, { $0.carbRatio[6] = 8.5 }),
            (69, { $0.isf[14] = nil }),                          // ISF: afternoon segment removed (4 → 3)
            (71, { $0.workout = (150, 170) }),
            (75, { $0.basal[18] = 0.95 }),
            (78, { $0.carbRatio[11] = nil }),                    // carb ratio: lunch segment removed (4 → 3)
            (80, { $0.isf[6] = 40 }),
            (84, { $0.basal[9] = 1.0; $0.basal[15] = 1.0 }),     // basal: two new segments (5 → 7)
            (86, { $0.basal[10] = $0.basal[9]; $0.basal[9] = nil }), // basal: 09:00 segment moved to 10:00, same rate
            (87, { $0.carbRatio[7] = $0.carbRatio[6]; $0.carbRatio[6] = nil }), // carb ratio: breakfast moved 06:00 → 07:00
            (88, { $0.targets[7] = nil }),                       // correction range: daytime segment removed (3 → 2)
            (90, { $0.targets[0] = (100, 110) }),
        ]

        for (index, adjustment) in adjustments.enumerated() {
            adjustment.change(&state)
            // Vary the time of day so entries don't all fall on the same hour.
            let date = start.addingTimeInterval(TimeInterval(hours: Double(adjustment.day * 24 + 8 + index % 12)))
            snapshots.append(state.snapshot(at: date))
        }
        return snapshots.reversed()
    }

    private struct State {
        // Schedules: start hour (after midnight) → value. Every schedule keeps a 0 key.
        var basal: [Double: Double] = [0: 0.85, 3: 0.75, 6: 1.0, 12: 0.95, 18: 0.85]
        var carbRatio: [Double: Double] = [0: 12, 6: 10, 11: 12]
        var isf: [Double: Double] = [0: 50, 6: 45, 14: 55]
        var targets: [Double: (Double, Double)] = [0: (100, 110), 7: (95, 105)]
        var preMeal: (Double, Double) = (80, 90)
        var workout: (Double, Double) = (140, 160)
        var suspendThreshold: Double = 70
        var maximumBasal: Double = 3.0
        var maximumBolus: Double = 8.0

        /// Schedule items sorted by start time.
        private func items<T>(_ schedule: [Double: T]) -> [RepeatingScheduleValue<T>] {
            schedule.keys.sorted().map { RepeatingScheduleValue(startTime: .hours($0), value: schedule[$0]!) }
        }

        func snapshot(at date: Date) -> StoredSettings {
            let mgdL = HKUnit.milligramsPerDeciliter
            return StoredSettings(
                date: date,
                glucoseTargetRangeSchedule: GlucoseRangeSchedule(unit: mgdL, dailyItems: items(targets).map {
                    RepeatingScheduleValue(startTime: $0.startTime, value: DoubleRange(minValue: $0.value.0, maxValue: $0.value.1))
                }),
                preMealTargetRange: HKQuantity(unit: mgdL, doubleValue: preMeal.0)...HKQuantity(unit: mgdL, doubleValue: preMeal.1),
                workoutTargetRange: HKQuantity(unit: mgdL, doubleValue: workout.0)...HKQuantity(unit: mgdL, doubleValue: workout.1),
                maximumBasalRatePerHour: maximumBasal,
                maximumBolus: maximumBolus,
                suspendThreshold: GlucoseThreshold(unit: mgdL, value: suspendThreshold),
                defaultRapidActingModel: StoredInsulinModel(modelType: .rapidAdult, delay: 600, actionDuration: 21600, peakActivity: 4500),
                basalRateSchedule: BasalRateSchedule(dailyItems: items(basal)),
                insulinSensitivitySchedule: InsulinSensitivitySchedule(unit: mgdL, dailyItems: items(isf)),  // Loop stores ISF in the glucose unit only
                carbRatioSchedule: CarbRatioSchedule(unit: .gram(), dailyItems: items(carbRatio)),
                bloodGlucoseUnit: mgdL
            )
        }
    }
}
#endif
