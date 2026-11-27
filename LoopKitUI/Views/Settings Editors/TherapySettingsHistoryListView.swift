//
//  TherapySettingsHistoryListView.swift
//  LoopKitUI
//
//  Copyright © 2026 LoopKit Authors. All rights reserved.
//

import SwiftUI
import LoopKit

/// The History tab of Therapy Settings: one row per therapy setting, each opening that
/// setting's history. History is loaded once for all rows, off the main thread.
struct TherapySettingsHistoryListView: View {
    let settings: [TherapySetting]
    let settingsProvider: SettingsHistoryProvider

    private enum LoadState {
        case loading
        /// Changes for each setting, in the same order as `settings`.
        case loaded([[TherapySettingChange]])
        case failed
    }

    @State private var state: LoadState = .loading

    var body: some View {
        Group {
            switch state {
            case .loading:
                SwiftUI.ProgressView(LocalizedString("Loading history…", comment: "Loading indicator for therapy settings history"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed:
                failedView
            case .loaded(let changes):
                list(changes)
            }
        }
        // Reloads each time the tab is shown, so a change saved a moment ago appears.
        .task { await load() }
    }

    private func list(_ changes: [[TherapySettingChange]]) -> some View {
        List {
            Section(footer: Text(LocalizedString("History starts when this feature was installed. Changes made before then are not available.", comment: "Footer explaining the start of therapy settings history"))) {
                ForEach(settings.indices, id: \.self) { index in
                    let setting = settings[index]
                    let settingChanges = index < changes.count ? changes[index] : []
                    NavigationLink(destination: TherapySettingHistoryView(therapySetting: setting, changes: settingChanges)) {
                        row(setting: setting, changes: settingChanges)
                    }
                    .disabled(settingChanges.isEmpty)
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private func row(setting: TherapySetting, changes: [TherapySettingChange]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(setting.title)
            Text(subtitle(setting: setting, changes: changes))
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 2)
    }

    private func subtitle(setting: TherapySetting, changes: [TherapySettingChange]) -> String {
        guard let newest = changes.first else {
            return LocalizedString("No history recorded", comment: "Therapy settings history row: nothing recorded")
        }
        guard TherapySettingHistoryFilter.hasValue(newest.settings, for: setting) || changes.count > 1 else {
            return LocalizedString("Not set", comment: "Shown when a therapy setting had no value")
        }
        guard changes.count > 1 else {
            return LocalizedString("No changes recorded yet", comment: "Therapy settings history row: only the current value is recorded")
        }
        return String(format: LocalizedString("Last changed %1$@ · History entries: %2$d", comment: "Therapy settings history row (1: relative date of the last change, 2: number of entries)"),
                      relativeDate(for: newest.date), changes.count)
    }

    private var failedView: some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle")
                .font(.largeTitle)
                .foregroundColor(.secondary)
                .accessibilityHidden(true)
            Text(LocalizedString("Couldn't load history", comment: "Therapy settings history load error title"))
                .font(.headline)
            Button(LocalizedString("Try Again", comment: "Retry loading therapy settings history")) {
                Task { await load() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func load() async {
        do {
            let entries = try await settingsProvider()
            let filtered = await Task.detached(priority: .userInitiated) { [settings] in
                settings.map { TherapySettingHistoryFilter.filterToChanges(entries, for: $0) }
            }.value
            state = .loaded(filtered)
        } catch {
            state = .failed
        }
    }
}
