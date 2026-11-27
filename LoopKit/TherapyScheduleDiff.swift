//
//  TherapyScheduleDiff.swift
//  LoopKit
//
//  Copyright © 2026 LoopKit Authors. All rights reserved.
//

import Foundation

/// One difference between two versions of a daily schedule (basal rates, carb ratios,
/// insulin sensitivities, correction ranges). Times are seconds after midnight.
public enum ScheduleSegmentChange<T: Equatable>: Equatable {
    /// A segment's start time changed; its value did not.
    case moved(from: TimeInterval, to: TimeInterval, value: T)
    /// The segment starting at this time has a new value.
    case changed(at: TimeInterval, from: T, to: T)
    /// A new segment starts at this time.
    case added(at: TimeInterval, value: T)
    /// The segment that started at this time no longer exists.
    case removed(at: TimeInterval, value: T)

    /// The time used to order changes: the segment's (old) start time.
    public var time: TimeInterval {
        switch self {
        case .moved(let from, _, _): return from
        case .changed(let at, _, _), .added(let at, _), .removed(let at, _): return at
        }
    }
}

public enum TherapyScheduleDiff {

    /// The changes that turn `old` into `new`, ordered by time of day.
    ///
    /// A removed segment and an added segment with the same value count as a move when
    /// no unchanged segment starts between the two times (so a move never jumps over
    /// another segment). If several added segments qualify, the nearest one is taken.
    /// Values are compared exactly, so convert both schedules to the same unit first.
    public static func changes<T: Equatable>(from old: [RepeatingScheduleValue<T>],
                                             to new: [RepeatingScheduleValue<T>]) -> [ScheduleSegmentChange<T>] {
        let newValues = Dictionary(new.map { ($0.startTime, $0.value) }, uniquingKeysWith: { first, _ in first })
        let oldValues = Dictionary(old.map { ($0.startTime, $0.value) }, uniquingKeysWith: { first, _ in first })
        let common = Set(newValues.keys).intersection(oldValues.keys)
        var added = Set(newValues.keys).subtracting(oldValues.keys).sorted()
        var removed: [TimeInterval] = []
        var result: [ScheduleSegmentChange<T>] = []

        for time in Set(oldValues.keys).subtracting(newValues.keys).sorted() {
            let value = oldValues[time]!
            let candidates = added.indices.filter { index in
                let destination = added[index]
                let (low, high) = (min(time, destination), max(time, destination))
                return newValues[destination] == value && !common.contains { $0 > low && $0 < high }
            }
            if let match = candidates.min(by: { abs(added[$0] - time) < abs(added[$1] - time) }) {
                result.append(.moved(from: time, to: added.remove(at: match), value: value))
            } else {
                removed.append(time)
            }
        }
        for time in common where newValues[time] != oldValues[time] {
            result.append(.changed(at: time, from: oldValues[time]!, to: newValues[time]!))
        }
        result += added.map { .added(at: $0, value: newValues[$0]!) }
        result += removed.map { .removed(at: $0, value: oldValues[$0]!) }
        return result.sorted { $0.time < $1.time }
    }
}
