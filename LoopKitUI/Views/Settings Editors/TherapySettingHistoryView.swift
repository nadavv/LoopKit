//
//  TherapySettingHistoryView.swift
//  LoopKitUI
//
//  Copyright © 2026 LoopKit Authors. All rights reserved.
//

import SwiftUI
import LoopKit
import HealthKit

/// Read-only history of one therapy setting: a two-way comparison between any two
/// recorded values and a timeline of every recorded value.
///
/// Entries are numbered oldest = #1 so numbers stay stable as new changes are added,
/// and so entries with the same relative date ("2 months ago") can be told apart.
/// Entry #N with index 0 is the setting's current value ("Now").
public struct TherapySettingHistoryView: View {
    let therapySetting: TherapySetting
    let changes: [TherapySettingChange]
    @EnvironmentObject private var displayGlucosePreference: DisplayGlucosePreference

    /// Index of the newer entry being compared (0 = Now).
    @State private var newerIndex: Int = 0
    /// Index of the older entry being compared; always greater than `newerIndex`.
    @State private var olderIndex: Int = 1

    /// - Parameter changes: The setting's distinct values, newest-first, as produced by
    ///   `TherapySettingHistoryFilter.filterToChanges`.
    public init(therapySetting: TherapySetting, changes: [TherapySettingChange]) {
        self.therapySetting = therapySetting
        self.changes = changes
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if changes.count > 1 {
                    comparisonSection
                } else {
                    singleEntryNote
                }
                timelineSection
            }
            .padding(.horizontal)
            .padding(.vertical, 12)
        }
        .background(Color(.systemGroupedBackground).edgesIgnoringSafeArea(.all))
        .navigationTitle(therapySetting.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Entry labels

    private func entryTag(_ index: Int) -> String {
        "#\(changes.count - index)"
    }

    private func entryDate(_ index: Int) -> String {
        let change = changes[index]
        let relative = relativeDate(for: change.date)
        return change.isEarliestKnown
            ? String(format: LocalizedString("on or before %@", comment: "Date of a history entry whose real start date is unknown (1: date)"), relative)
            : relative
    }

    private func entryLabel(_ index: Int) -> String {
        "\(entryTag(index)) · \(entryDate(index))"
    }

    // MARK: - Single entry

    private var singleEntryNote: some View {
        Text(LocalizedString("No earlier values recorded yet. When you change this setting, its previous value will appear here so you can compare.", comment: "Shown in therapy setting history when only one value has been recorded"))
            .font(.subheadline)
            .foregroundColor(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground))
            .cornerRadius(12)
    }

    // MARK: - Comparison

    private var comparisonSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(LocalizedString("Compare", comment: "Comparison section header"))
                .font(.subheadline)
                .fontWeight(.semibold)

            HStack(alignment: .top, spacing: 10) {
                entryChip(label: LocalizedString("Newer", comment: "Compare chip: the newer of the two compared entries"),
                          color: .accentColor,
                          selection: newerBinding,
                          range: 0..<(changes.count - 1))
                entryChip(label: LocalizedString("Older", comment: "Compare chip: the older of the two compared entries"),
                          color: .orange,
                          selection: $olderIndex,
                          range: (newerIndex + 1)..<changes.count)
            }

            comparisonTable
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(12)
    }

    // Choosing a newer entry at or below the older one slides the older entry down,
    // keeping newer above older.
    private var newerBinding: Binding<Int> {
        Binding(
            get: { newerIndex },
            set: { newValue in
                newerIndex = newValue
                if olderIndex <= newValue {
                    olderIndex = newValue + 1
                }
            }
        )
    }

    /// A compact two-line chip; tapping it opens a menu of all selectable entries.
    private func entryChip(label: String, color: Color, selection: Binding<Int>, range: Range<Int>) -> some View {
        Menu {
            Picker(label, selection: selection) {
                ForEach(range, id: \.self) { index in
                    Text("\(entryLabel(index)) (\(shortDate(changes[index].date)))")
                        .tag(index)
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.caption2)
                    .fontWeight(.semibold)
                    .foregroundColor(color)
                HStack(spacing: 4) {
                    Text(entryTag(selection.wrappedValue))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundColor(.primary)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                Text("\(entryDate(selection.wrappedValue)) · \(shortDate(changes[selection.wrappedValue].date))")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(color.opacity(0.1))
            .cornerRadius(10)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(color.opacity(0.35), lineWidth: 1))
        }
        .accessibilityLabel(String(format: LocalizedString("%1$@ entry: %2$@", comment: "Accessibility: compare chip (1: Newer/Older, 2: entry label)"), label, entryLabel(selection.wrappedValue)))
        .accessibilityHint(LocalizedString("Choose a different entry to compare", comment: "Accessibility hint for compare chip"))
    }

    private var newerColumnTitle: String {
        newerIndex == 0 ? LocalizedString("Now", comment: "Column header: current value") : entryTag(newerIndex)
    }

    private var olderColumnTitle: String {
        entryTag(olderIndex)
    }

    @ViewBuilder
    private var comparisonTable: some View {
        let newer = changes[newerIndex].settings
        let older = changes[olderIndex].settings
        VStack(spacing: 0) {
            columnHeaders
            switch therapySetting {
            case .basalRate:
                basalRows(newer: newer, older: older)
            case .carbRatio:
                scheduleRows(newer: newer.carbRatioSchedule.map { ($0.items, $0.unit) },
                             older: older.carbRatioSchedule.map { ($0.items, $0.unit) },
                             displayUnit: .gram(),
                             format: { formatNumber($0, maxFractionDigits: 1) })
            case .insulinSensitivity:
                let glucoseUnit = displayGlucosePreference.unit
                scheduleRows(newer: newer.insulinSensitivitySchedule.map { (TherapySettingHistoryFilter.insulinSensitivityItems($0, in: glucoseUnit), glucoseUnit) },
                             older: older.insulinSensitivitySchedule.map { (TherapySettingHistoryFilter.insulinSensitivityItems($0, in: glucoseUnit), glucoseUnit) },
                             displayUnit: glucoseUnit,
                             format: formatGlucose)
            case .glucoseTargetRange:
                correctionRangeRows(newer: newer, older: older)
            case .suspendThreshold:
                singleValueRow(title: LocalizedString("Suspend At", comment: "Suspend threshold row label"),
                               newer: newer.suspendThreshold.flatMap { convert($0.value, from: $0.unit, to: displayGlucosePreference.unit) },
                               older: older.suspendThreshold.flatMap { convert($0.value, from: $0.unit, to: displayGlucosePreference.unit) },
                               format: formatGlucose)
            case .deliveryLimits:
                singleValueRow(title: LocalizedString("Max Basal", comment: "Max basal rate row label"),
                               newer: newer.maximumBasalRatePerHour,
                               older: older.maximumBasalRatePerHour,
                               format: formatInsulinRate)
                singleValueRow(title: LocalizedString("Max Bolus", comment: "Max bolus row label"),
                               newer: newer.maximumBolus,
                               older: older.maximumBolus,
                               format: { formatNumber($0, maxFractionDigits: 2) })
            case .insulinModel:
                textRow(title: LocalizedString("Model", comment: "Insulin model row label"),
                        newer: newer.defaultRapidActingModel.map { displayName(for: $0.modelType) },
                        older: older.defaultRapidActingModel.map { displayName(for: $0.modelType) })
            case .preMealCorrectionRangeOverride, .workoutCorrectionRangeOverride:
                let isPreMeal = therapySetting == .preMealCorrectionRangeOverride
                textRow(title: LocalizedString("Range", comment: "Correction range override row label"),
                        newer: (isPreMeal ? newer.preMealTargetRange : newer.workoutTargetRange).flatMap(formatQuantityRange),
                        older: (isPreMeal ? older.preMealTargetRange : older.workoutTargetRange).flatMap(formatQuantityRange))
            case .none:
                EmptyView()
            }
        }
    }

    private var columnHeaders: some View {
        HStack {
            Spacer().frame(width: firstColumnWidth)
            Text(newerColumnTitle)
                .foregroundColor(.accentColor)
                .frame(maxWidth: .infinity)
            Text(olderColumnTitle)
                .foregroundColor(.orange)
                .frame(maxWidth: .infinity)
            Text(LocalizedString("Δ", comment: "Column header: difference"))
                .foregroundColor(.secondary)
                .frame(width: deltaColumnWidth, alignment: .trailing)
        }
        .font(.caption.weight(.semibold))
        .padding(.bottom, 4)
    }

    private var firstColumnWidth: CGFloat { 72 }
    private var deltaColumnWidth: CGFloat { 60 }

    /// - Parameter note: Shown under the title, e.g. whether a schedule segment starts at
    ///   this time only in the newer ("added") or only in the older ("removed") schedule.
    private func row(title: String, note: String? = nil, newer: String?, older: String?, delta: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.caption)
                    .foregroundColor(.secondary)
                if let note {
                    Text(note)
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.secondary)
                }
            }
            .frame(width: firstColumnWidth, alignment: .leading)
            Text(newer ?? notSetText)
                .font(.subheadline.weight(.medium).monospacedDigit())
                .foregroundColor(newer == nil ? .secondary : .primary)
                .frame(maxWidth: .infinity)
            Text(older ?? notSetText)
                .font(.subheadline.monospacedDigit())
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity)
            Text(delta)
                .font(.caption.monospacedDigit())
                // Neutral color: a change is neither good nor bad by itself.
                .foregroundColor(delta == "=" || delta == "—" ? .secondary : .primary)
                .frame(width: deltaColumnWidth, alignment: .trailing)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }

    private var notSetText: String {
        LocalizedString("Not set", comment: "Shown when a therapy setting had no value")
    }

    // MARK: Rows per setting

    @ViewBuilder
    private func basalRows(newer: StoredSettings, older: StoredSettings) -> some View {
        let newerItems = newer.basalRateSchedule?.items ?? []
        let olderItems = older.basalRateSchedule?.items ?? []
        ForEach(mergedTimeSlots(newerItems.map(\.startTime), olderItems.map(\.startTime)), id: \.self) { time in
            let newerValue = valueAt(time, in: newerItems)
            let olderValue = valueAt(time, in: olderItems)
            row(title: formatTimeOfDay(time),
                note: segmentNote(time, newer: newerItems, older: olderItems),
                newer: newerValue.map(formatInsulinRate),
                older: olderValue.map(formatInsulinRate),
                delta: delta(newerValue, olderValue, format: formatInsulinRate))
        }
        Divider().padding(.vertical, 4)
        let newerTotal = newer.basalRateSchedule?.total()
        let olderTotal = older.basalRateSchedule?.total()
        row(title: LocalizedString("Total U/day", comment: "Daily basal total row label"),
            newer: newerTotal.map { formatNumber($0, maxFractionDigits: 2) },
            older: olderTotal.map { formatNumber($0, maxFractionDigits: 2) },
            delta: delta(newerTotal, olderTotal, format: { formatNumber($0, maxFractionDigits: 2) }))
    }

    @ViewBuilder
    private func scheduleRows(newer: ([RepeatingScheduleValue<Double>], HKUnit)?,
                              older: ([RepeatingScheduleValue<Double>], HKUnit)?,
                              displayUnit: HKUnit,
                              format: @escaping (Double) -> String) -> some View {
        let newerItems = newer.map { convertItems($0.0, from: $0.1, to: displayUnit) } ?? []
        let olderItems = older.map { convertItems($0.0, from: $0.1, to: displayUnit) } ?? []
        ForEach(mergedTimeSlots(newerItems.map(\.startTime), olderItems.map(\.startTime)), id: \.self) { time in
            let newerValue = valueAt(time, in: newerItems)
            let olderValue = valueAt(time, in: olderItems)
            row(title: formatTimeOfDay(time),
                note: segmentNote(time, newer: newerItems, older: olderItems),
                newer: newerValue.map(format),
                older: olderValue.map(format),
                delta: delta(newerValue, olderValue, format: format))
        }
    }

    @ViewBuilder
    private func correctionRangeRows(newer: StoredSettings, older: StoredSettings) -> some View {
        let unit = displayGlucosePreference.unit
        let newerItems = rangeItems(newer.glucoseTargetRangeSchedule, unit: unit)
        let olderItems = rangeItems(older.glucoseTargetRangeSchedule, unit: unit)
        ForEach(mergedTimeSlots(newerItems.map(\.startTime), olderItems.map(\.startTime)), id: \.self) { time in
            let newerRange = valueAt(time, in: newerItems)
            let olderRange = valueAt(time, in: olderItems)
            row(title: formatTimeOfDay(time),
                note: segmentNote(time, newer: newerItems, older: olderItems),
                newer: newerRange.map(formatRange),
                older: olderRange.map(formatRange),
                delta: newerRange == nil || olderRange == nil ? "—" : (newerRange == olderRange ? "=" : "≠"))
        }
    }

    /// "added" when a segment starts at `time` only in the newer schedule, "removed" when
    /// only in the older one. Explains rows that differ only because segments moved.
    private func segmentNote<T>(_ time: TimeInterval, newer: [RepeatingScheduleValue<T>], older: [RepeatingScheduleValue<T>]) -> String? {
        let inNewer = newer.contains { $0.startTime == time }
        let inOlder = older.contains { $0.startTime == time }
        guard !newer.isEmpty, !older.isEmpty, inNewer != inOlder else { return nil }
        return inNewer
            ? LocalizedString("added", comment: "Compare table: a schedule segment starts at this time only in the newer entry")
            : LocalizedString("removed", comment: "Compare table: a schedule segment starts at this time only in the older entry")
    }

    private func singleValueRow(title: String, newer: Double?, older: Double?, format: @escaping (Double) -> String) -> some View {
        row(title: title, newer: newer.map(format), older: older.map(format), delta: delta(newer, older, format: format))
    }

    private func textRow(title: String, newer: String?, older: String?) -> some View {
        row(title: title, newer: newer, older: older,
            delta: newer == nil && older == nil ? "—" : (newer == older ? "=" : "≠"))
    }

    // MARK: - Timeline

    private var timelineSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(String(format: LocalizedString("History entries: %d", comment: "Timeline header (1: number of entries)"), changes.count))
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)
                .padding(.bottom, 10)

            ForEach(changes.indices, id: \.self) { index in
                timelineRow(index)
                    .padding(.bottom, index == changes.count - 1 ? 0 : 2)
            }
        }
    }

    private func timelineRow(_ index: Int) -> some View {
        let isNewer = index == newerIndex
        let isOlder = index == olderIndex && changes.count > 1
        let isLast = index == changes.count - 1
        let markerColor: Color = isNewer ? .accentColor : isOlder ? .orange : Color.secondary.opacity(0.4)

        return HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 0) {
                Circle()
                    .fill(markerColor)
                    .frame(width: isNewer || isOlder ? 14 : 10, height: isNewer || isOlder ? 14 : 10)
                    .padding(.top, 4)
                if !isLast {
                    Rectangle()
                        .fill(Color.secondary.opacity(0.2))
                        .frame(width: 2)
                }
            }
            .frame(width: 14)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if index == 0 {
                        badge(LocalizedString("Now", comment: "Badge for the current value of a therapy setting"), color: .accentColor)
                    } else if isNewer {
                        badge(LocalizedString("Newer", comment: "Badge for the newer compared entry"), color: .accentColor)
                    }
                    if isOlder {
                        badge(LocalizedString("Older", comment: "Badge for the older compared entry"), color: .orange)
                    }
                    Text(entryTag(index))
                        .font(.caption.monospacedDigit())
                        .foregroundColor(.secondary)
                    Text(entryDate(index))
                        .font(.subheadline)
                        .fontWeight(isNewer || isOlder ? .semibold : .regular)
                    Spacer()
                    Text(shortDate(changes[index].date))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                summary(index)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 10)
            .background(isOlder ? Color.orange.opacity(0.06) : isNewer ? Color.accentColor.opacity(0.06) : Color(.secondarySystemGroupedBackground))
            .cornerRadius(10)
            .contentShape(Rectangle())
            .onTapGesture { select(index) }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(entryLabel(index))
            .accessibilityHint(isNewer || isOlder || changes.count < 2 ? "" : LocalizedString("Tap to compare", comment: "Accessibility hint: tap a history entry to compare it"))
            .accessibilityAddTraits(isNewer || isOlder ? [] : .isButton)
        }
    }

    private func select(_ index: Int) {
        guard changes.count > 1, index != newerIndex, index != olderIndex else { return }
        withAnimation(.easeInOut(duration: 0.2)) {
            if index < newerIndex {
                newerIndex = index
            } else {
                olderIndex = index
            }
        }
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2)
            .fontWeight(.bold)
            .foregroundColor(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color)
            .cornerRadius(4)
    }

    // MARK: - Timeline summaries
    //
    // Each timeline row says what changed compared with the entry before it (the next
    // older one), e.g. "06:00: 1.05 → 1.15", "Added 21:00: 0.80", "Moved 06:00 → 07:00".
    // The oldest entry has nothing to compare with and describes its starting state.

    /// Maximum change lines per timeline row before "+N more".
    private static let maxSummaryLines = 3

    @ViewBuilder
    private func summary(_ index: Int) -> some View {
        let settings = changes[index].settings
        let previous = index + 1 < changes.count ? changes[index + 1].settings : nil
        let lines = summaryLines(settings, previous: previous)
        let shown = Array(lines.prefix(Self.maxSummaryLines))
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(shown.indices, id: \.self) { Text(shown[$0]) }
                if lines.count > shown.count {
                    Text(String(format: LocalizedString("+%d more", comment: "Timeline row: number of further changes not listed"), lines.count - shown.count))
                }
            }
            if therapySetting == .basalRate, let total = settings.basalRateSchedule?.total() {
                Spacer()
                Text(String(format: LocalizedString("%@ U/day", comment: "Daily basal total (1: amount)"), formatNumber(total, maxFractionDigits: 2)))
                    .fontWeight(.medium)
            }
        }
    }

    private func summaryLines(_ settings: StoredSettings, previous: StoredSettings?) -> [String] {
        let glucoseUnit = displayGlucosePreference.unit
        switch therapySetting {
        case .basalRate:
            return scheduleSummary(settings.basalRateSchedule?.items, previous: previous.map { $0.basalRateSchedule?.items },
                                   format: { formatInsulinRate($0) + " " + LocalizedString("U/hr", comment: "Unit: insulin units per hour") })
        case .carbRatio:
            return scheduleSummary(settings.carbRatioSchedule.map { convertItems($0.items, from: $0.unit, to: .gram()) },
                                   previous: previous.map { $0.carbRatioSchedule.map { convertItems($0.items, from: $0.unit, to: .gram()) } },
                                   format: { formatNumber($0, maxFractionDigits: 1) + " g/U" })
        case .insulinSensitivity:
            let isfItems = { (schedule: InsulinSensitivitySchedule) in TherapySettingHistoryFilter.insulinSensitivityItems(schedule, in: glucoseUnit) }
            return scheduleSummary(settings.insulinSensitivitySchedule.map(isfItems),
                                   previous: previous.map { $0.insulinSensitivitySchedule.map(isfItems) },
                                   format: { formatGlucose($0) + " " + glucoseUnitLabel + "/U" })
        case .glucoseTargetRange:
            return scheduleSummary(settings.glucoseTargetRangeSchedule.map { rangeItems($0, unit: glucoseUnit) },
                                   previous: previous.map { $0.glucoseTargetRangeSchedule.map { rangeItems($0, unit: glucoseUnit) } },
                                   format: { formatRange($0) + " " + glucoseUnitLabel })
        case .suspendThreshold:
            let value: (StoredSettings) -> String? = { s in
                s.suspendThreshold.flatMap { self.convert($0.value, from: $0.unit, to: glucoseUnit) }.map { self.formatGlucose($0) + " " + self.glucoseUnitLabel }
            }
            return valueSummary(title: nil, value(settings), previous: previous.map(value))
        case .deliveryLimits:
            let maxBasal: (StoredSettings) -> String? = { s in s.maximumBasalRatePerHour.map { self.formatInsulinRate($0) + " " + LocalizedString("U/hr", comment: "Unit: insulin units per hour") } }
            let maxBolus: (StoredSettings) -> String? = { s in s.maximumBolus.map { self.formatNumber($0, maxFractionDigits: 2) + " U" } }
            return valueSummary(title: LocalizedString("Max basal", comment: "Delivery limits: maximum basal rate"), maxBasal(settings), previous: previous.map(maxBasal))
                + valueSummary(title: LocalizedString("Max bolus", comment: "Delivery limits: maximum bolus"), maxBolus(settings), previous: previous.map(maxBolus))
        case .insulinModel:
            let model: (StoredSettings) -> String? = { s in s.defaultRapidActingModel.map { self.displayName(for: $0.modelType) } }
            return valueSummary(title: nil, model(settings), previous: previous.map(model))
        case .preMealCorrectionRangeOverride, .workoutCorrectionRangeOverride:
            let isPreMeal = therapySetting == .preMealCorrectionRangeOverride
            let range: (StoredSettings) -> String? = { s in
                (isPreMeal ? s.preMealTargetRange : s.workoutTargetRange).flatMap(self.formatQuantityRange).map { $0 + " " + self.glucoseUnitLabel }
            }
            return valueSummary(title: nil, range(settings), previous: previous.map(range))
        case .none:
            return []
        }
    }

    /// One line for a single value: its value for the oldest entry, "old → new" when it
    /// changed, nothing when it didn't (e.g. the other delivery limit changed).
    /// - Parameter previous: nil for the oldest entry; `.some(nil)` when the previous entry had no value.
    private func valueSummary(title: String?, _ value: String?, previous: String??) -> [String] {
        let prefix = title.map { $0 + " " } ?? ""
        guard let previous else {
            return [prefix + (value ?? notSetText)]
        }
        guard previous != value else { return [] }
        return [prefix + (previous ?? notSetText) + " → " + (value ?? notSetText)]
    }

    /// The changes from the previous schedule to this one, in time order.
    /// - Parameter previous: nil for the oldest entry; `.some(nil)` when the previous entry had no schedule.
    private func scheduleSummary<T: Equatable>(_ items: [RepeatingScheduleValue<T>]?,
                                               previous: [RepeatingScheduleValue<T>]??,
                                               format: (T) -> String) -> [String] {
        guard let items else {
            return [notSetText]
        }
        guard let previous else {
            return [String(format: LocalizedString("First recorded · %@", comment: "Timeline: oldest schedule entry (1: number of time segments)"), segmentCount(items.count))]
        }
        guard let previousItems = previous else {
            return [String(format: LocalizedString("Set · %@", comment: "Timeline: schedule set after having no value (1: number of time segments)"), segmentCount(items.count))]
        }

        return TherapyScheduleDiff.changes(from: previousItems, to: items).map { change in
            switch change {
            case .moved(let from, let to, let value):
                return String(format: LocalizedString("Moved %1$@ → %2$@ (%3$@)", comment: "Timeline: a schedule segment's start time changed (1: old time, 2: new time, 3: value)"),
                              formatTimeOfDay(from), formatTimeOfDay(to), format(value))
            case .changed(let at, let from, let to):
                return String(format: LocalizedString("%1$@: %2$@ → %3$@", comment: "Timeline: a schedule value changed (1: time, 2: old value, 3: new value)"),
                              formatTimeOfDay(at), format(from), format(to))
            case .added(let at, let value):
                return String(format: LocalizedString("Added %1$@: %2$@", comment: "Timeline: a schedule segment was added (1: start time, 2: value)"),
                              formatTimeOfDay(at), format(value))
            case .removed(let at, let value):
                return String(format: LocalizedString("Removed %1$@ (was %2$@)", comment: "Timeline: a schedule segment was removed (1: start time, 2: its value)"),
                              formatTimeOfDay(at), format(value))
            }
        }
    }

    private func segmentCount(_ count: Int) -> String {
        count == 1
            ? LocalizedString("1 time segment", comment: "Number of time segments in a schedule, singular")
            : String(format: LocalizedString("%d time segments", comment: "Number of time segments in a schedule, plural"), count)
    }

    // MARK: - Values and units

    private var glucoseUnitLabel: String {
        displayGlucosePreference.unit.shortLocalizedUnitString()
    }

    /// Converts between units, or returns nil when they are incompatible:
    /// `HKQuantity.doubleValue(for:)` raises an uncatchable exception in that case,
    /// and a display screen must never crash Loop.
    private func convert(_ value: Double, from unit: HKUnit, to target: HKUnit) -> Double? {
        let quantity = HKQuantity(unit: unit, doubleValue: value)
        guard quantity.is(compatibleWith: target) else { return nil }
        return quantity.doubleValue(for: target)
    }

    private func convertItems(_ items: [RepeatingScheduleValue<Double>], from unit: HKUnit, to target: HKUnit) -> [RepeatingScheduleValue<Double>] {
        items.compactMap { item in
            convert(item.value, from: unit, to: target).map { RepeatingScheduleValue(startTime: item.startTime, value: $0) }
        }
    }

    private func rangeItems(_ schedule: GlucoseRangeSchedule?, unit: HKUnit) -> [RepeatingScheduleValue<DoubleRange>] {
        guard let schedule else { return [] }
        return schedule.items.compactMap { item in
            guard let low = convert(item.value.minValue, from: schedule.unit, to: unit),
                  let high = convert(item.value.maxValue, from: schedule.unit, to: unit) else { return nil }
            return RepeatingScheduleValue(startTime: item.startTime, value: DoubleRange(minValue: low, maxValue: high))
        }
    }

    private func mergedTimeSlots(_ a: [TimeInterval], _ b: [TimeInterval]) -> [TimeInterval] {
        Set(a + b).sorted()
    }

    /// The schedule value in effect at `time` (seconds after midnight).
    private func valueAt<T>(_ time: TimeInterval, in items: [RepeatingScheduleValue<T>]) -> T? {
        items.last { $0.startTime <= time }?.value
    }

    private func delta(_ newer: Double?, _ older: Double?, format: (Double) -> String) -> String {
        guard let newer, let older else { return "—" }
        let difference = newer - older
        let formatted = format(abs(difference))
        // Compare what the user would see, so a difference that rounds to zero shows "=".
        guard formatted != format(0) else { return "=" }
        return (difference > 0 ? "+" : "−") + formatted
    }

    // MARK: - Formatting

    /// Insulin rates keep up to 3 decimals: pumps with 0.025 U/hr steps must show
    /// 0.075, not a rounded 0.07 or 0.08.
    private func formatInsulinRate(_ value: Double) -> String {
        formatNumber(value, minFractionDigits: 2, maxFractionDigits: 3)
    }

    private func formatGlucose(_ value: Double) -> String {
        formatNumber(value, maxFractionDigits: displayGlucosePreference.unit == .millimolesPerLiter ? 1 : 0)
    }

    private func formatRange(_ range: DoubleRange) -> String {
        "\(formatGlucose(range.minValue))–\(formatGlucose(range.maxValue))"
    }

    private func formatQuantityRange(_ range: ClosedRange<HKQuantity>) -> String? {
        let unit = displayGlucosePreference.unit
        guard range.lowerBound.is(compatibleWith: unit), range.upperBound.is(compatibleWith: unit) else { return nil }
        return "\(formatGlucose(range.lowerBound.doubleValue(for: unit)))–\(formatGlucose(range.upperBound.doubleValue(for: unit)))"
    }

    private func formatNumber(_ value: Double, minFractionDigits: Int = 0, maxFractionDigits: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = minFractionDigits
        formatter.maximumFractionDigits = maxFractionDigits
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    /// Same names as the insulin model editor.
    private func displayName(for modelType: StoredInsulinModel.ModelType) -> String {
        switch modelType {
        case .rapidAdult: return ExponentialInsulinModelPreset.rapidActingAdult.title
        case .rapidChild: return ExponentialInsulinModelPreset.rapidActingChild.title
        case .fiasp: return ExponentialInsulinModelPreset.fiasp.title
        case .lyumjev: return ExponentialInsulinModelPreset.lyumjev.title
        case .afrezza: return ExponentialInsulinModelPreset.afrezza.title
        }
    }

    /// Schedule times are offsets from midnight in the schedule's own time zone, so
    /// they are formatted as wall-clock times without applying any time zone or DST.
    private func formatTimeOfDay(_ interval: TimeInterval) -> String {
        Self.timeOfDayFormatter.string(from: Date(timeIntervalSinceReferenceDate: interval))
    }

    private static let timeOfDayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter
    }()

    private func shortDate(_ date: Date) -> String {
        Self.shortDateFormatter.string(from: date)
    }

    private static let shortDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        return formatter
    }()
}

private let relativeDateFormatter: RelativeDateTimeFormatter = {
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .full
    formatter.dateTimeStyle = .named
    return formatter
}()

func relativeDate(for date: Date, now: Date = Date()) -> String {
    relativeDateFormatter.localizedString(for: date, relativeTo: now)
}

// MARK: - Previews

#if DEBUG && targetEnvironment(simulator)
struct TherapySettingHistoryView_Previews: PreviewProvider {
    static let entries = TherapySettingsHistorySimulation.history().map { TherapySettingsHistoryEntry(settings: $0) }

    static func preview(_ setting: TherapySetting) -> some View {
        NavigationView {
            TherapySettingHistoryView(therapySetting: setting, changes: TherapySettingHistoryFilter.filterToChanges(entries, for: setting))
        }
    }

    static var previews: some View {
        Group {
            preview(.basalRate).previewDisplayName("Basal Rates")
            preview(.insulinSensitivity).previewDisplayName("Insulin Sensitivities")
            preview(.glucoseTargetRange).previewDisplayName("Correction Range")
            preview(.deliveryLimits).previewDisplayName("Delivery Limits")
        }
        .environmentObject(DisplayGlucosePreference(displayGlucoseUnit: .milligramsPerDeciliter))
    }
}
#endif
