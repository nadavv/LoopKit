//
//  TherapySettingHistoryView.swift
//  LoopKitUI
//
//  Copyright © 2026 LoopKit Authors. All rights reserved.
//

import SwiftUI
import LoopKit
import HealthKit

// MARK: - Data Model

struct TherapySettingSnapshot: Identifiable {
    let id = UUID()
    let date: Date
    let settings: StoredSettings
}

// MARK: - Main History View

public struct TherapySettingHistoryView: View {
    let therapySetting: TherapySetting
    let settingsProvider: SettingsHistoryProvider?
    @EnvironmentObject private var displayGlucosePreference: DisplayGlucosePreference

    @State private var allSnapshots: [TherapySettingSnapshot] = []
    @State private var isLoading = true
    @State private var currentIndex: Int = 0
    @State private var comparisonIndex: Int = 1
    @State private var trendAnalysis: TrendAnalysis?

    public init(therapySetting: TherapySetting, settingsProvider: SettingsHistoryProvider?) {
        self.therapySetting = therapySetting
        self.settingsProvider = settingsProvider
    }

    private var currentSnapshot: TherapySettingSnapshot? {
        guard currentIndex < allSnapshots.count else { return nil }
        return allSnapshots[currentIndex]
    }

    private var comparedSnapshot: TherapySettingSnapshot? {
        guard comparisonIndex < allSnapshots.count else { return nil }
        return allSnapshots[comparisonIndex]
    }

    // Setting `currentIndex` directly can leave `comparisonIndex` ≤ it, which
    // breaks the "current is always above comparing" invariant. Route picker
    // changes through this binding so comparing slides down when needed.
    private var currentBinding: Binding<Int> {
        Binding(
            get: { currentIndex },
            set: { newValue in
                currentIndex = newValue
                if comparisonIndex <= newValue {
                    comparisonIndex = newValue + 1
                }
            }
        )
    }

    public var body: some View {
        Group {
            if isLoading {
                loadingView
            } else if allSnapshots.isEmpty {
                emptyView
            } else {
                historyContent
            }
        }
        .task { await loadHistory() }
    }

    // MARK: States

    private var loadingView: some View {
        VStack(spacing: 12) {
            Spacer()
            SwiftUI.ProgressView()
                .scaleEffect(1.3)
            Text(LocalizedString("Loading history…", comment: "Loading indicator for therapy setting history"))
                .font(.body)
                .foregroundColor(.secondary)
            Spacer()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(LocalizedString("Loading setting history", comment: "Accessibility label for loading state"))
    }

    private var emptyView: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 56))
                .foregroundColor(.secondary)
                .accessibilityHidden(true)
            Text(LocalizedString("No Changes Recorded", comment: "Title when no therapy setting history exists"))
                .font(.title3)
                .fontWeight(.semibold)
            Text(String(format: LocalizedString("When you change your %@, previous values will be saved here so you can review your history.", comment: "Subtitle when no therapy setting history exists (1: setting name)"), therapySetting.title))
                .font(.body)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Spacer()
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Content

    private var historyContent: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let trend = trendAnalysis, allSnapshots.count > 2 {
                    trendInsightBanner(trend)
                }

                if allSnapshots.count > 1 {
                    comparisonSection
                }

                timelineSection
            }
            .padding(.horizontal)
            .padding(.vertical, 12)
        }
    }

    // MARK: - Trend Insights

    private func trendInsightBanner(_ trend: TrendAnalysis) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text(LocalizedString("Insight", comment: "Trend insight banner title"))
                    .font(.subheadline)
                    .fontWeight(.semibold)
            } icon: {
                Image(systemName: trendIcon(trend.direction))
                    .foregroundColor(trendColor(trend.direction))
            }

            Text(trendDescription(trend))
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)

            Text(trendDetail(trend))
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(trendColor(trend.direction).opacity(0.08))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(trendColor(trend.direction).opacity(0.2), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
    }

    private func trendIcon(_ direction: TrendDirection) -> String {
        switch direction {
        case .increasing: return "arrow.up.right"
        case .decreasing: return "arrow.down.right"
        case .stable: return "equal.circle"
        case .fluctuating: return "arrow.up.arrow.down"
        }
    }

    private func trendColor(_ direction: TrendDirection) -> Color {
        switch direction {
        case .increasing: return .orange
        case .decreasing: return .blue
        case .stable: return .green
        case .fluctuating: return .purple
        }
    }

    private func trendDescription(_ trend: TrendAnalysis) -> String {
        let settingName = therapySetting.title
        switch trend.direction {
        case .increasing:
            return String(format: LocalizedString("Your %1$@ has been increasing over the past %2$d days.", comment: "Trend: increasing (%1$@: setting name, %2$d: days)"), settingName, trend.spanDays)
        case .decreasing:
            return String(format: LocalizedString("Your %1$@ has been decreasing over the past %2$d days.", comment: "Trend: decreasing (%1$@: setting name, %2$d: days)"), settingName, trend.spanDays)
        case .stable:
            return String(format: LocalizedString("Your %@ has remained stable.", comment: "Trend: stable (1: setting name)"), settingName)
        case .fluctuating:
            return String(format: LocalizedString("Your %@ has been fluctuating without a clear trend.", comment: "Trend: fluctuating (1: setting name)"), settingName)
        }
    }

    private func trendDetail(_ trend: TrendAnalysis) -> String {
        let unit = valueUnitLabel
        switch trend.direction {
        case .stable:
            return String(format: LocalizedString("Stayed near %1$@ %2$@ across %3$d changes.", comment: "Trend detail: stable (%1$@: value, %2$@: unit, %3$d: changes)"), formatTrendValue(trend.newestValue), unit, trend.dataPoints)
        default:
            return String(format: LocalizedString("%1$@ %2$@ → %3$@ %4$@ (%5$+.0f%%) across %6$d changes.", comment: "Trend detail (%1$@: old value, %2$@: unit, %3$@: new value, %4$@: unit, %5$+.0f: percent, %6$d: count)"), formatTrendValue(trend.oldestValue), unit, formatTrendValue(trend.newestValue), unit, trend.percentChange, trend.dataPoints)
        }
    }

    // The `value` argument here comes from `TrendAnalysis.oldestValue` /
    // `newestValue`, which are produced by
    // `TherapySettingHistoryFilter.extractRepresentativeValue`. See the
    // canonical-units doc at the top of `TherapySettingHistoryFilter.swift`:
    // glucose-related values are mg/dL and ISF is mg/dL/U here, regardless of
    // how the underlying `StoredSettings` happened to be stored. Keep this
    // formatter in sync with that contract.
    private func formatTrendValue(_ value: Double) -> String {
        switch therapySetting {
        case .basalRate:
            return String(format: "%.1f", value)
        case .suspendThreshold, .glucoseTargetRange:
            // Canonical input: mg/dL. Convert for display when user prefers mmol/L.
            let glucoseUnit = displayGlucosePreference.unit
            if glucoseUnit == .millimolesPerLiter {
                let mmol = HKQuantity(unit: .milligramsPerDeciliter, doubleValue: value).doubleValue(for: .millimolesPerLiter)
                return String(format: "%.1f", mmol)
            }
            return String(format: "%.0f", value)
        case .insulinSensitivity:
            // Canonical input: mg/dL/U. Convert to mmol/L/U for display when needed.
            let glucoseUnit = displayGlucosePreference.unit
            if glucoseUnit == .millimolesPerLiter {
                let canonicalISFUnit = HKUnit.milligramsPerDeciliter.unitDivided(by: .internationalUnit())
                let displayISFUnit = HKUnit.millimolesPerLiter.unitDivided(by: .internationalUnit())
                let mmol = HKQuantity(unit: canonicalISFUnit, doubleValue: value).doubleValue(for: displayISFUnit)
                return String(format: "%.1f", mmol)
            }
            return String(format: "%.0f", value)
        default:
            return String(format: "%.1f", value)
        }
    }

    private var valueUnitLabel: String {
        switch therapySetting {
        case .basalRate: return "U/day"
        case .carbRatio: return "g/U"
        case .insulinSensitivity:
            return displayGlucosePreference.unit == .millimolesPerLiter ? "mmol/L/U" : "mg/dL/U"
        case .glucoseTargetRange, .suspendThreshold:
            return displayGlucosePreference.unit == .millimolesPerLiter ? "mmol/L" : "mg/dL"
        case .deliveryLimits: return "U/hr"
        default: return ""
        }
    }

    // MARK: - Comparison Section

    private var comparisonSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            comparisonHeader
            comparisonTable
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(12)
    }

    private var comparisonHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(LocalizedString("Compare", comment: "Comparison section header"))
                .font(.subheadline)
                .fontWeight(.semibold)

            if allSnapshots.count > 2 {
                HStack(alignment: .top, spacing: 16) {
                    pickerColumn(
                        label: LocalizedString("Current", comment: "Picker label: current snapshot"),
                        binding: currentBinding,
                        range: 0..<(allSnapshots.count - 1)
                    )
                    pickerColumn(
                        label: LocalizedString("Comparing", comment: "Picker label: comparing snapshot"),
                        binding: $comparisonIndex,
                        range: (currentIndex + 1)..<allSnapshots.count
                    )
                }
            } else if let current = currentSnapshot, let compared = comparedSnapshot {
                HStack(spacing: 6) {
                    Text(relativeDate(for: current.date))
                    Text("→")
                    Text(relativeDate(for: compared.date))
                }
                .font(.subheadline)
                .foregroundColor(.secondary)
            }
        }
    }

    private func pickerColumn(label: String, binding: Binding<Int>, range: Range<Int>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption)
                .foregroundColor(.secondary)
            Picker(label, selection: binding) {
                ForEach(range, id: \.self) { index in
                    Text(relativeDate(for: allSnapshots[index].date))
                        .tag(index)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
        }
    }

    @ViewBuilder
    private var comparisonTable: some View {
        if let current = currentSnapshot, let compared = comparedSnapshot {
            switch therapySetting {
            case .basalRate:
                basalComparisonTable(current: current.settings, past: compared.settings, pastDate: compared.date)
            case .carbRatio:
                scheduleComparisonTable(
                    currentItems: current.settings.carbRatioSchedule?.items,
                    pastItems: compared.settings.carbRatioSchedule?.items,
                    pastDate: compared.date,
                    formatValue: { String(format: "%.1f", $0) },
                    unitLabel: "g/U"
                )
            case .insulinSensitivity:
                isfComparisonTable(current: current.settings, past: compared.settings, pastDate: compared.date)
            case .glucoseTargetRange:
                correctionRangeComparisonTable(current: current.settings, past: compared.settings, pastDate: compared.date)
            case .suspendThreshold:
                scalarComparisonTable(current: current.settings, past: compared.settings, pastDate: compared.date)
            case .deliveryLimits:
                deliveryLimitsComparisonTable(current: current.settings, past: compared.settings, pastDate: compared.date)
            case .insulinModel:
                insulinModelComparison(current: current.settings, past: compared.settings, pastDate: compared.date)
            case .preMealCorrectionRangeOverride, .workoutCorrectionRangeOverride:
                overrideRangeComparison(current: current.settings, past: compared.settings, pastDate: compared.date)
            case .none:
                EmptyView()
            }
        }
    }

    // MARK: Basal Comparison

    private func basalComparisonTable(current: StoredSettings, past: StoredSettings, pastDate: Date) -> some View {
        let currentItems = current.basalRateSchedule?.items ?? []
        let pastItems = past.basalRateSchedule?.items ?? []
        let allTimes = mergedTimeSlots(currentItems, pastItems)

        return VStack(spacing: 0) {
            comparisonColumnHeaders(pastDate: pastDate)

            ForEach(Array(allTimes.enumerated()), id: \.offset) { _, time in
                let currentVal = valueAt(time: time, in: currentItems)
                let pastVal = valueAt(time: time, in: pastItems)
                scheduleComparisonRow(
                    time: time,
                    currentValue: currentVal.map { String(format: "%.2f", $0) },
                    pastValue: pastVal.map { String(format: "%.2f", $0) },
                    delta: deltaString(current: currentVal, past: pastVal, format: "%+.2f")
                )
            }

            Divider().padding(.vertical, 4)

            let currentTotal = current.basalRateSchedule?.total()
            let pastTotal = past.basalRateSchedule?.total()
            HStack {
                Text(LocalizedString("Total", comment: "Total row label in comparison table"))
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .frame(width: 70, alignment: .leading)
                Text(currentTotal.map { String(format: "%.1f U", $0) } ?? "—")
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .frame(maxWidth: .infinity)
                Text(pastTotal.map { String(format: "%.1f U", $0) } ?? "—")
                    .font(.subheadline)
                    .frame(maxWidth: .infinity)
                    .foregroundColor(.secondary)
                Text(deltaString(current: currentTotal, past: pastTotal, format: "%+.1f"))
                    .font(.caption)
                    .foregroundColor(deltaColor(current: currentTotal, past: pastTotal))
                    .frame(width: 55, alignment: .trailing)
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: Schedule Comparison (generic)

    private func scheduleComparisonTable(
        currentItems: [RepeatingScheduleValue<Double>]?,
        pastItems: [RepeatingScheduleValue<Double>]?,
        pastDate: Date,
        formatValue: @escaping (Double) -> String,
        unitLabel: String
    ) -> some View {
        let current = currentItems ?? []
        let past = pastItems ?? []
        let allTimes = mergedTimeSlots(current, past)

        return VStack(spacing: 0) {
            comparisonColumnHeaders(pastDate: pastDate)

            ForEach(Array(allTimes.enumerated()), id: \.offset) { _, time in
                let currentVal = valueAt(time: time, in: current)
                let pastVal = valueAt(time: time, in: past)
                scheduleComparisonRow(
                    time: time,
                    currentValue: currentVal.map { formatValue($0) },
                    pastValue: pastVal.map { formatValue($0) },
                    delta: deltaString(current: currentVal, past: pastVal, format: "%+.1f")
                )
            }
        }
    }

    // MARK: ISF Comparison

    private func isfComparisonTable(current: StoredSettings, past: StoredSettings, pastDate: Date) -> some View {
        let glucoseUnit = displayGlucosePreference.unit
        let isfUnit = glucoseUnit.unitDivided(by: .internationalUnit())

        let currentItems = current.insulinSensitivitySchedule?.items ?? []
        let pastItems = past.insulinSensitivitySchedule?.items ?? []
        let currentStoredUnit = current.insulinSensitivitySchedule?.unit
        let pastStoredUnit = past.insulinSensitivitySchedule?.unit
        let allTimes = mergedTimeSlots(currentItems, pastItems)

        return VStack(spacing: 0) {
            comparisonColumnHeaders(pastDate: pastDate)

            ForEach(Array(allTimes.enumerated()), id: \.offset) { _, time in
                let rawCurrent = valueAt(time: time, in: currentItems)
                let rawPast = valueAt(time: time, in: pastItems)

                let currentConverted = rawCurrent.flatMap { val in
                    currentStoredUnit.map { HKQuantity(unit: $0, doubleValue: val).doubleValue(for: isfUnit) }
                }
                let pastConverted = rawPast.flatMap { val in
                    pastStoredUnit.map { HKQuantity(unit: $0, doubleValue: val).doubleValue(for: isfUnit) }
                }

                scheduleComparisonRow(
                    time: time,
                    currentValue: currentConverted.map { formatGlucoseValue($0) },
                    pastValue: pastConverted.map { formatGlucoseValue($0) },
                    delta: deltaString(current: currentConverted, past: pastConverted, format: "%+.0f")
                )
            }
        }
    }

    // MARK: Correction Range Comparison

    private func correctionRangeComparisonTable(current: StoredSettings, past: StoredSettings, pastDate: Date) -> some View {
        let glucoseUnit = displayGlucosePreference.unit
        let currentItems = current.glucoseTargetRangeSchedule?.schedule(for: glucoseUnit)?.items ?? []
        let pastItems = past.glucoseTargetRangeSchedule?.schedule(for: glucoseUnit)?.items ?? []
        let allTimes = mergedRangeTimeSlots(currentItems, pastItems)

        return VStack(spacing: 0) {
            comparisonColumnHeaders(pastDate: pastDate)

            ForEach(Array(allTimes.enumerated()), id: \.offset) { _, time in
                let currentRange = rangeAt(time: time, in: currentItems)
                let pastRange = rangeAt(time: time, in: pastItems)
                HStack {
                    Text(formatTimeOfDay(time))
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .frame(width: 70, alignment: .leading)
                    Text(currentRange.map { formatDoubleRange($0) } ?? "—")
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .frame(maxWidth: .infinity)
                    Text(pastRange.map { formatDoubleRange($0) } ?? "—")
                        .font(.subheadline)
                        .frame(maxWidth: .infinity)
                        .foregroundColor(.secondary)
                    let midCurrent = currentRange.map { ($0.minValue + $0.maxValue) / 2.0 }
                    let midPast = pastRange.map { ($0.minValue + $0.maxValue) / 2.0 }
                    Text(deltaString(current: midCurrent, past: midPast, format: "%+.0f"))
                        .font(.caption)
                        .foregroundColor(deltaColor(current: midCurrent, past: midPast))
                        .frame(width: 55, alignment: .trailing)
                }
                .padding(.vertical, 3)
            }
        }
    }

    // MARK: Scalar Comparison (Suspend Threshold)

    private func scalarComparisonTable(current: StoredSettings, past: StoredSettings, pastDate: Date) -> some View {
        let glucoseUnit = displayGlucosePreference.unit
        let currentVal = current.suspendThreshold.map {
            HKQuantity(unit: $0.unit, doubleValue: $0.value).doubleValue(for: glucoseUnit)
        }
        let pastVal = past.suspendThreshold.map {
            HKQuantity(unit: $0.unit, doubleValue: $0.value).doubleValue(for: glucoseUnit)
        }

        return VStack(spacing: 6) {
            comparisonColumnHeaders(pastDate: pastDate)
            HStack {
                Text(LocalizedString("Suspend At", comment: "Suspend threshold label"))
                    .font(.subheadline)
                    .frame(width: 70, alignment: .leading)
                Text(currentVal.map { formatGlucoseValue($0) } ?? "—")
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .frame(maxWidth: .infinity)
                Text(pastVal.map { formatGlucoseValue($0) } ?? "—")
                    .font(.subheadline)
                    .frame(maxWidth: .infinity)
                    .foregroundColor(.secondary)
                Text(deltaString(current: currentVal, past: pastVal, format: "%+.0f"))
                    .font(.caption)
                    .foregroundColor(deltaColor(current: currentVal, past: pastVal))
                    .frame(width: 55, alignment: .trailing)
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: Delivery Limits Comparison

    private func deliveryLimitsComparisonTable(current: StoredSettings, past: StoredSettings, pastDate: Date) -> some View {
        VStack(spacing: 6) {
            comparisonColumnHeaders(pastDate: pastDate)

            HStack {
                Text(LocalizedString("Max Basal", comment: "Max basal rate label"))
                    .font(.caption)
                    .frame(width: 70, alignment: .leading)
                Text(current.maximumBasalRatePerHour.map { String(format: "%.2f", $0) } ?? "—")
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .frame(maxWidth: .infinity)
                Text(past.maximumBasalRatePerHour.map { String(format: "%.2f", $0) } ?? "—")
                    .font(.subheadline)
                    .frame(maxWidth: .infinity)
                    .foregroundColor(.secondary)
                Text(deltaString(current: current.maximumBasalRatePerHour, past: past.maximumBasalRatePerHour, format: "%+.2f"))
                    .font(.caption)
                    .foregroundColor(deltaColor(current: current.maximumBasalRatePerHour, past: past.maximumBasalRatePerHour))
                    .frame(width: 55, alignment: .trailing)
            }
            .padding(.vertical, 3)

            HStack {
                Text(LocalizedString("Max Bolus", comment: "Max bolus label"))
                    .font(.caption)
                    .frame(width: 70, alignment: .leading)
                Text(current.maximumBolus.map { String(format: "%.1f", $0) } ?? "—")
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .frame(maxWidth: .infinity)
                Text(past.maximumBolus.map { String(format: "%.1f", $0) } ?? "—")
                    .font(.subheadline)
                    .frame(maxWidth: .infinity)
                    .foregroundColor(.secondary)
                Text(deltaString(current: current.maximumBolus, past: past.maximumBolus, format: "%+.1f"))
                    .font(.caption)
                    .foregroundColor(deltaColor(current: current.maximumBolus, past: past.maximumBolus))
                    .frame(width: 55, alignment: .trailing)
            }
            .padding(.vertical, 3)
        }
    }

    // MARK: Insulin Model Comparison

    private func insulinModelComparison(current: StoredSettings, past: StoredSettings, pastDate: Date) -> some View {
        VStack(spacing: 6) {
            comparisonColumnHeaders(pastDate: pastDate)
            HStack {
                Text(LocalizedString("Model", comment: "Insulin model label"))
                    .font(.subheadline)
                    .frame(width: 70, alignment: .leading)
                Text(current.defaultRapidActingModel.map { displayName(for: $0.modelType) } ?? "—")
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .frame(maxWidth: .infinity)
                Text(past.defaultRapidActingModel.map { displayName(for: $0.modelType) } ?? "—")
                    .font(.subheadline)
                    .frame(maxWidth: .infinity)
                    .foregroundColor(.secondary)
                let changed = current.defaultRapidActingModel?.modelType != past.defaultRapidActingModel?.modelType
                Image(systemName: changed ? "arrow.right.circle.fill" : "equal.circle")
                    .font(.caption)
                    .foregroundColor(changed ? .orange : .green)
                    .frame(width: 55, alignment: .trailing)
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: Override Range Comparison

    private func overrideRangeComparison(current: StoredSettings, past: StoredSettings, pastDate: Date) -> some View {
        let glucoseUnit = displayGlucosePreference.unit
        let currentRange: ClosedRange<HKQuantity>? = therapySetting == .preMealCorrectionRangeOverride
            ? current.preMealTargetRange : current.workoutTargetRange
        let pastRange: ClosedRange<HKQuantity>? = therapySetting == .preMealCorrectionRangeOverride
            ? past.preMealTargetRange : past.workoutTargetRange

        return VStack(spacing: 6) {
            comparisonColumnHeaders(pastDate: pastDate)
            HStack {
                Text(LocalizedString("Range", comment: "Range label"))
                    .font(.subheadline)
                    .frame(width: 70, alignment: .leading)
                Text(currentRange.map { formatQuantityRange($0, unit: glucoseUnit) } ?? "—")
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .frame(maxWidth: .infinity)
                Text(pastRange.map { formatQuantityRange($0, unit: glucoseUnit) } ?? "—")
                    .font(.subheadline)
                    .frame(maxWidth: .infinity)
                    .foregroundColor(.secondary)
                Spacer().frame(width: 55)
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: Comparison Helpers

    private func comparisonColumnHeaders(pastDate: Date) -> some View {
        HStack {
            Spacer().frame(width: 70)
            currentColumnHeaderText
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundColor(.accentColor)
                .frame(maxWidth: .infinity)
            Text(shortDate(pastDate))
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity)
            Text(LocalizedString("Δ", comment: "Column header: delta/change"))
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)
                .frame(width: 55, alignment: .trailing)
        }
        .padding(.bottom, 4)
    }

    private var currentColumnHeaderText: Text {
        if currentIndex == 0 {
            return Text(LocalizedString("Now", comment: "Column header: current value"))
        }
        if let currentDate = currentSnapshot?.date {
            return Text(shortDate(currentDate))
        }
        return Text("")
    }

    private func scheduleComparisonRow(time: TimeInterval, currentValue: String?, pastValue: String?, delta: String) -> some View {
        HStack {
            Text(formatTimeOfDay(time))
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(width: 70, alignment: .leading)
            Text(currentValue ?? "—")
                .font(.subheadline)
                .fontWeight(.medium)
                .frame(maxWidth: .infinity)
            Text(pastValue ?? "—")
                .font(.subheadline)
                .frame(maxWidth: .infinity)
                .foregroundColor(.secondary)
            Text(delta)
                .font(.caption)
                .foregroundColor(delta.hasPrefix("+") ? .orange : delta.hasPrefix("-") ? .blue : .secondary)
                .frame(width: 55, alignment: .trailing)
        }
        .padding(.vertical, 3)
    }

    // MARK: - Timeline Section

    private var timelineSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(String(format: LocalizedString("%d changes recorded", comment: "Timeline header (1: count)"), allSnapshots.count))
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.secondary)
                Spacer()
            }
            .padding(.bottom, 10)

            ForEach(Array(allSnapshots.enumerated()), id: \.element.id) { index, snapshot in
                let isCurrent = index == currentIndex
                let isSelected = index == comparisonIndex
                let isLast = index == allSnapshots.count - 1

                HStack(alignment: .top, spacing: 10) {
                    // Timeline dot and line
                    VStack(spacing: 0) {
                        Circle()
                            .fill(isCurrent ? Color.accentColor : isSelected ? Color.orange : Color.secondary.opacity(0.4))
                            .frame(width: isSelected ? 14 : 10, height: isSelected ? 14 : 10)
                            .padding(.top, 4)
                            .accessibilityHidden(true)
                        if !isLast {
                            Rectangle()
                                .fill(Color.secondary.opacity(0.2))
                                .frame(width: 2)
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(width: 14)

                    // Entry content
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            if isCurrent {
                                Text(LocalizedString("Current", comment: "Badge for the current therapy setting value"))
                                    .font(.caption2)
                                    .fontWeight(.bold)
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.accentColor)
                                    .cornerRadius(4)
                            }
                            if isSelected && !isCurrent {
                                Text(LocalizedString("Comparing", comment: "Badge for selected comparison entry"))
                                    .font(.caption2)
                                    .fontWeight(.bold)
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.orange)
                                    .cornerRadius(4)
                            }
                            Text(relativeDate(for: snapshot.date))
                                .font(.subheadline)
                                .fontWeight(isCurrent || isSelected ? .semibold : .regular)
                            Spacer()
                            Text(shortDate(snapshot.date))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }

                        timelineValueSummary(snapshot: snapshot)
                    }
                    .padding(.vertical, 8)
                    .padding(.horizontal, 10)
                    .background(isSelected ? Color.orange.opacity(0.06) : Color(.secondarySystemGroupedBackground))
                    .cornerRadius(10)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard !isCurrent, !isSelected else { return }
                        withAnimation(.easeInOut(duration: 0.2)) {
                            if index < currentIndex {
                                currentIndex = index
                            } else {
                                comparisonIndex = index
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(isCurrent
                        ? LocalizedString("Current value", comment: "Accessibility: current entry")
                        : String(format: LocalizedString("Value from %@", comment: "Accessibility: past entry (1: date)"), relativeDate(for: snapshot.date)))
                    .accessibilityHint(accessibilityHint(forIndex: index, isCurrent: isCurrent, isSelected: isSelected))
                    .accessibilityAddTraits(isCurrent || isSelected ? [] : .isButton)
                }
                .padding(.bottom, isLast ? 0 : 2)
            }
        }
    }

    @ViewBuilder
    private func timelineValueSummary(snapshot: TherapySettingSnapshot) -> some View {
        switch therapySetting {
        case .basalRate:
            if let schedule = snapshot.settings.basalRateSchedule {
                HStack {
                    Text(schedule.items.map { String(format: "%.2f", $0.value) }.joined(separator: " / "))
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Text(String(format: "%.1f U/day", schedule.total()))
                        .font(.caption)
                        .fontWeight(.medium)
                }
            }
        case .carbRatio:
            if let items = snapshot.settings.carbRatioSchedule?.items {
                Text(items.map { String(format: "%.0f", $0.value) }.joined(separator: " / ") + " g/U")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        case .insulinSensitivity:
            if let items = snapshot.settings.insulinSensitivitySchedule?.items {
                let unit = snapshot.settings.insulinSensitivitySchedule?.unit
                let isfUnit = displayGlucosePreference.unit.unitDivided(by: .internationalUnit())
                let converted = items.map { item -> String in
                    let val = unit.map { HKQuantity(unit: $0, doubleValue: item.value).doubleValue(for: isfUnit) } ?? item.value
                    return formatGlucoseValue(val)
                }
                Text(converted.joined(separator: " / ") + " /U")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        case .glucoseTargetRange:
            if let schedule = snapshot.settings.glucoseTargetRangeSchedule?.schedule(for: displayGlucosePreference.unit) {
                Text(schedule.items.map { formatDoubleRange($0.value) }.joined(separator: " / "))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        case .suspendThreshold:
            if let threshold = snapshot.settings.suspendThreshold {
                let val = HKQuantity(unit: threshold.unit, doubleValue: threshold.value).doubleValue(for: displayGlucosePreference.unit)
                Text(formatGlucoseValue(val))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        case .deliveryLimits:
            HStack {
                if let rate = snapshot.settings.maximumBasalRatePerHour {
                    Text(String(format: "%.2f U/hr", rate))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                if let bolus = snapshot.settings.maximumBolus {
                    Text(String(format: "%.1f U max", bolus))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        case .insulinModel:
            if let model = snapshot.settings.defaultRapidActingModel {
                Text(displayName(for: model.modelType))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        case .preMealCorrectionRangeOverride:
            if let range = snapshot.settings.preMealTargetRange {
                Text(formatQuantityRange(range, unit: displayGlucosePreference.unit))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        case .workoutCorrectionRangeOverride:
            if let range = snapshot.settings.workoutTargetRange {
                Text(formatQuantityRange(range, unit: displayGlucosePreference.unit))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        case .none:
            EmptyView()
        }
    }

    private func accessibilityHint(forIndex index: Int, isCurrent: Bool, isSelected: Bool) -> String {
        if isCurrent || isSelected { return "" }
        return index < currentIndex
            ? LocalizedString("Tap to set as current value", comment: "Accessibility: tap to set as current")
            : LocalizedString("Tap to compare with current value", comment: "Accessibility: tap to compare")
    }

    // MARK: - Data Loading

    private func loadHistory() async {
        guard let provider = settingsProvider else {
            isLoading = false
            return
        }

        do {
            let allSettings = try await provider()
            let changes = TherapySettingHistoryFilter.filterToChanges(allSettings, for: therapySetting)
            allSnapshots = changes.map { TherapySettingSnapshot(date: $0.date, settings: $0.settings) }
            trendAnalysis = TherapySettingHistoryFilter.analyzeTrend(changes, for: therapySetting)
            currentIndex = 0
            comparisonIndex = allSnapshots.count > 1 ? 1 : 0
        } catch {
            allSnapshots = []
        }
        isLoading = false
    }

    // MARK: - Formatting Helpers

    private func mergedTimeSlots(_ a: [RepeatingScheduleValue<Double>], _ b: [RepeatingScheduleValue<Double>]) -> [TimeInterval] {
        let times = Set(a.map(\.startTime) + b.map(\.startTime))
        return times.sorted()
    }

    private func mergedRangeTimeSlots(_ a: [RepeatingScheduleValue<DoubleRange>], _ b: [RepeatingScheduleValue<DoubleRange>]) -> [TimeInterval] {
        let times = Set(a.map(\.startTime) + b.map(\.startTime))
        return times.sorted()
    }

    private func valueAt(time: TimeInterval, in items: [RepeatingScheduleValue<Double>]) -> Double? {
        var result: Double?
        for item in items {
            if item.startTime <= time {
                result = item.value
            } else {
                break
            }
        }
        return result
    }

    private func rangeAt(time: TimeInterval, in items: [RepeatingScheduleValue<DoubleRange>]) -> DoubleRange? {
        var result: DoubleRange?
        for item in items {
            if item.startTime <= time {
                result = item.value
            } else {
                break
            }
        }
        return result
    }

    private func deltaString(current: Double?, past: Double?, format: String) -> String {
        guard let c = current, let p = past else { return "—" }
        let diff = c - p
        if abs(diff) < 0.001 { return "=" }
        return String(format: format, diff)
    }

    private func deltaColor(current: Double?, past: Double?) -> Color {
        guard let c = current, let p = past else { return .secondary }
        let diff = c - p
        if abs(diff) < 0.001 { return .secondary }
        return diff > 0 ? .orange : .blue
    }

    private func formatGlucoseValue(_ value: Double) -> String {
        if displayGlucosePreference.unit == .millimolesPerLiter {
            return String(format: "%.1f", value)
        }
        return String(format: "%.0f", value)
    }

    private func formatDoubleRange(_ range: DoubleRange) -> String {
        if displayGlucosePreference.unit == .millimolesPerLiter {
            return String(format: "%.1f–%.1f", range.minValue, range.maxValue)
        }
        return String(format: "%.0f–%.0f", range.minValue, range.maxValue)
    }

    private func formatQuantityRange(_ range: ClosedRange<HKQuantity>, unit: HKUnit) -> String {
        let low = range.lowerBound.doubleValue(for: unit)
        let high = range.upperBound.doubleValue(for: unit)
        if unit == .millimolesPerLiter {
            return String(format: "%.1f–%.1f", low, high)
        }
        return String(format: "%.0f–%.0f", low, high)
    }

    private func displayName(for modelType: StoredInsulinModel.ModelType) -> String {
        switch modelType {
        case .rapidAdult: return LocalizedString("Rapid Adult", comment: "Insulin model name")
        case .rapidChild: return LocalizedString("Rapid Child", comment: "Insulin model name")
        case .fiasp: return "Fiasp"
        case .lyumjev: return "Lyumjev"
        case .afrezza: return "Afrezza"
        }
    }

    private static let timeOfDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .short
        return f
    }()

    private static let shortDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .short
        return f
    }()

    private func formatTimeOfDay(_ interval: TimeInterval) -> String {
        let date = Calendar.current.startOfDay(for: Date()).addingTimeInterval(interval)
        return Self.timeOfDayFormatter.string(from: date)
    }

    private func shortDate(_ date: Date) -> String {
        Self.shortDateFormatter.string(from: date)
    }
}

// MARK: - Relative Date Formatting

private let relativeDateFormatter: RelativeDateTimeFormatter = {
    let f = RelativeDateTimeFormatter()
    f.unitsStyle = .full
    f.dateTimeStyle = .named
    return f
}()

private func relativeDate(for date: Date, now: Date = Date()) -> String {
    return relativeDateFormatter.localizedString(for: date, relativeTo: now)
}

// MARK: - Previews

#if DEBUG
struct TherapySettingHistoryView_Previews: PreviewProvider {

    static let mgdL = HKUnit.milligramsPerDeciliter
    static let isfUnit = HKUnit.milligramsPerDeciliter.unitDivided(by: .internationalUnit())

    static func daysAgo(_ n: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: -n, to: Date())!
    }

    // NOTE: A near-identical fixture generator exists for the runtime simulator path in
    // Loop/View Controllers/StatusTableViewController.swift (`simulatedSettingsHistory()`).
    // They intentionally diverge (count, cadence, fields populated) — this one is preview-only;
    // the other is the production-realistic simulator fixture. Keep them in sync in spirit:
    // changes to the StoredSettings shape likely need to land in both.
    static func generateLongHistory() -> [StoredSettings] {
        var settings: [StoredSettings] = []
        for i in 0..<25 {
            let baseRate = 0.5 + Double(i % 8) * 0.05
            let maxBasal = 3.0 + Double(i % 5) * 0.5
            let threshold = 55.0 + Double(i % 4) * 5.0
            let carbRatio = 10.0 + Double(i % 6)
            let isf = 40.0 + Double(i % 5) * 5.0

            settings.append(StoredSettings(
                date: daysAgo(i * 3),
                glucoseTargetRangeSchedule: GlucoseRangeSchedule(unit: mgdL, dailyItems: [
                    RepeatingScheduleValue(startTime: 0, value: DoubleRange(minValue: 95 + Double(i % 3) * 5, maxValue: 110 + Double(i % 3) * 5)),
                    RepeatingScheduleValue(startTime: 21600, value: DoubleRange(minValue: 90 + Double(i % 4) * 5, maxValue: 105 + Double(i % 4) * 5)),
                ]),
                maximumBasalRatePerHour: maxBasal,
                maximumBolus: 6.0 + Double(i % 3) * 2.0,
                suspendThreshold: GlucoseThreshold(unit: mgdL, value: threshold),
                defaultRapidActingModel: StoredInsulinModel(
                    modelType: i % 3 == 0 ? .rapidChild : .rapidAdult,
                    delay: 600, actionDuration: 21600, peakActivity: 10800
                ),
                basalRateSchedule: BasalRateSchedule(dailyItems: [
                    RepeatingScheduleValue(startTime: 0, value: baseRate),
                    RepeatingScheduleValue(startTime: 21600, value: baseRate + 0.1),
                    RepeatingScheduleValue(startTime: 43200, value: baseRate + 0.05),
                ]),
                insulinSensitivitySchedule: InsulinSensitivitySchedule(unit: isfUnit, dailyItems: [
                    RepeatingScheduleValue(startTime: 0, value: isf),
                    RepeatingScheduleValue(startTime: 21600, value: isf - 5),
                ]),
                carbRatioSchedule: CarbRatioSchedule(unit: .gram(), dailyItems: [
                    RepeatingScheduleValue(startTime: 0, value: carbRatio),
                    RepeatingScheduleValue(startTime: 21600, value: carbRatio - 2),
                ])
            ))
        }
        return settings
    }

    static let longHistoryProvider: SettingsHistoryProvider = {
        return generateLongHistory()
    }

    static var previews: some View {
        Group {
            NavigationView {
                TherapySettingHistoryView(therapySetting: .basalRate, settingsProvider: longHistoryProvider)
                    .navigationTitle("Basal Rates")
                    .navigationBarTitleDisplayMode(.inline)
            }
            .previewDisplayName("Basal (Comparison)")

            NavigationView {
                TherapySettingHistoryView(therapySetting: .suspendThreshold, settingsProvider: longHistoryProvider)
                    .navigationTitle("Suspend Threshold")
                    .navigationBarTitleDisplayMode(.inline)
            }
            .previewDisplayName("Suspend Threshold")

            NavigationView {
                TherapySettingHistoryView(therapySetting: .deliveryLimits, settingsProvider: longHistoryProvider)
                    .navigationTitle("Delivery Limits")
                    .navigationBarTitleDisplayMode(.inline)
            }
            .previewDisplayName("Delivery Limits")

            NavigationView {
                TherapySettingHistoryView(therapySetting: .basalRate, settingsProvider: nil)
                    .navigationTitle("Basal Rates")
                    .navigationBarTitleDisplayMode(.inline)
            }
            .previewDisplayName("Empty State")
        }
        .environmentObject(DisplayGlucosePreference(displayGlucoseUnit: .milligramsPerDeciliter))
    }
}
#endif
