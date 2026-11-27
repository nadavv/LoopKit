//
//  TherapySettingsHistoryStore.swift
//  LoopKit
//
//  Copyright © 2026 LoopKit Authors. All rights reserved.
//

import Foundation
import os.log

/// One recorded state of the user's therapy settings.
public struct TherapySettingsHistoryEntry: Codable {
    /// When this state was recorded.
    public var date: Date { settings.date }
    /// The therapy settings at `date`. Only therapy fields are kept (see
    /// `TherapySettingsHistoryStore.therapyOnly`); device and notification data are not.
    public let settings: StoredSettings
    /// True for the oldest entry recovered from Loop's short-lived settings cache when
    /// the log was first created: the values may have been set before `date`.
    public let isEarliestKnown: Bool

    public init(settings: StoredSettings, isEarliestKnown: Bool = false) {
        self.settings = settings
        self.isEarliestKnown = isEarliestKnown
    }
}

/// A permanent, append-only log of therapy settings changes.
///
/// Loop's `SettingsStore` keeps settings snapshots only for its local cache duration
/// (7 days) and writes one on many unrelated events (app launch, pod change, override,
/// notification permissions). This log instead records an entry only when a therapy
/// setting actually changes, and is never purged, so it can back a long-term history.
///
/// Stored as a small JSON file next to Loop's Core Data store, so "Reset Loop" removes
/// it together with the rest of Loop's data. Loop's Core Data model is not touched.
public actor TherapySettingsHistoryStore {

    public typealias SnapshotSource = () async throws -> [StoredSettings]

    private struct FileContents: Codable {
        var version: Int
        var entries: [TherapySettingsHistoryEntry]
    }

    private static let fileVersion = 1

    private let fileURL: URL
    private let bootstrapSource: SnapshotSource?
    private let simulatedHistory: (() -> [StoredSettings])?
    private let log = OSLog(category: "TherapySettingsHistoryStore")

    private var entriesCache: [TherapySettingsHistoryEntry]?
    private var loadTask: Task<[TherapySettingsHistoryEntry], Error>?

    /// - Parameters:
    ///   - directoryURL: Directory for the log file (Loop passes its Core Data directory).
    ///   - bootstrapSource: Called once, when no log file exists yet, to recover recent
    ///     history from Loop's settings cache.
    ///   - simulatedHistory: Simulator only: synthetic older entries written once, when
    ///     the log is first created, so the UI can be exercised with a long history.
    public init(directoryURL: URL,
                fileName: String = "TherapySettingsHistory.json",
                bootstrapSource: SnapshotSource? = nil,
                simulatedHistory: (() -> [StoredSettings])? = nil) {
        self.fileURL = directoryURL.appendingPathComponent(fileName)
        self.bootstrapSource = bootstrapSource
        self.simulatedHistory = simulatedHistory
    }

    /// All entries, newest-first.
    public func entries() async throws -> [TherapySettingsHistoryEntry] {
        try await loadedEntries().reversed()
    }

    /// Records the settings if any therapy setting differs from the entry before it.
    /// Non-therapy changes (overrides, device changes, notification settings, time
    /// zone only) are ignored.
    public func record(_ settings: StoredSettings) async {
        do {
            var entries = try await loadedEntries()
            let entry = TherapySettingsHistoryEntry(settings: Self.therapyOnly(settings))

            // Entries are kept oldest-first. Insert by date so that two records that
            // arrive out of order still end up in the right place.
            let index = entries.firstIndex { $0.date > entry.date } ?? entries.endIndex
            if index > entries.startIndex {
                let previous = entries[entries.index(before: index)]
                guard TherapySettingHistoryFilter.anyTherapySettingChanged(from: previous.settings, to: entry.settings) else {
                    return
                }
            }
            entries.insert(entry, at: index)
            try write(entries)
            entriesCache = entries
        } catch {
            log.error("Failed to record therapy settings history: %{public}@", String(describing: error))
        }
    }

    // MARK: - Loading

    private func loadedEntries() async throws -> [TherapySettingsHistoryEntry] {
        if let entriesCache {
            return entriesCache
        }
        // Actor methods can interleave at `await`; share one load so that concurrent
        // callers never bootstrap twice.
        if loadTask == nil {
            loadTask = Task { try await self.loadFromDiskOrBootstrap() }
        }
        do {
            let entries = try await loadTask!.value
            if entriesCache == nil {
                entriesCache = entries
            }
            return entriesCache!
        } catch {
            loadTask = nil
            throw error
        }
    }

    private func loadFromDiskOrBootstrap() async throws -> [TherapySettingsHistoryEntry] {
        if FileManager.default.fileExists(atPath: fileURL.path) {
            let data = try Data(contentsOf: fileURL)
            do {
                let contents = try JSONDecoder().decode(FileContents.self, from: data)
                return contents.entries.sorted { $0.date < $1.date }
            } catch {
                // Keep the unreadable file for diagnosis instead of overwriting it, and
                // start a new log.
                let backupURL = fileURL.deletingPathExtension().appendingPathExtension("corrupt-\(Int(Date().timeIntervalSince1970)).json")
                try? FileManager.default.moveItem(at: fileURL, to: backupURL)
                log.error("Unreadable therapy settings history moved to %{public}@: %{public}@", backupURL.lastPathComponent, String(describing: error))
            }
        }

        var snapshots: [StoredSettings] = []
        do {
            snapshots = try await bootstrapSource?() ?? []
        } catch {
            // Start without recovered history rather than fail: a failed load here
            // would also block recording of new changes.
            log.error("Could not recover recent settings for history: %{public}@", String(describing: error))
        }
        let entries = Self.bootstrapEntries(from: snapshots, simulated: simulatedHistory?() ?? [])
        try write(entries)
        return entries
    }

    /// Collapses cached snapshots into entries, oldest-first, keeping only snapshots
    /// where a therapy setting changed. The oldest recovered entry is flagged as
    /// earliest-known because its values may predate the cache.
    static func bootstrapEntries(from snapshots: [StoredSettings], simulated: [StoredSettings]) -> [TherapySettingsHistoryEntry] {
        var recovered = snapshots.sorted { $0.date < $1.date }
        var entries: [TherapySettingsHistoryEntry] = []

        if !simulated.isEmpty {
            // Simulator: synthetic history first, then real snapshots once therapy was
            // configured (earlier ones would sit between fake and real entries as gaps).
            recovered = recovered.filter { $0.basalRateSchedule != nil }
            let oldestReal = recovered.first?.date ?? Date()
            entries = simulated
                .filter { $0.date < oldestReal }
                .sorted { $0.date < $1.date }
                .map { TherapySettingsHistoryEntry(settings: therapyOnly($0)) }
        }

        for snapshot in recovered {
            let settings = therapyOnly(snapshot)
            if let previous = entries.last,
               !TherapySettingHistoryFilter.anyTherapySettingChanged(from: previous.settings, to: settings) {
                continue
            }
            entries.append(TherapySettingsHistoryEntry(settings: settings, isEarliestKnown: entries.isEmpty))
        }
        return entries
    }

    private func write(_ entries: [TherapySettingsHistoryEntry]) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(FileContents(version: Self.fileVersion, entries: entries))
        // Loop records settings while the phone is locked, so match the protection
        // class of Loop's Core Data store.
        try data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// The settings with only the fields the history uses: no device token, devices,
    /// notification settings, overrides or presets.
    static func therapyOnly(_ settings: StoredSettings) -> StoredSettings {
        StoredSettings(date: settings.date,
                       controllerTimeZone: settings.controllerTimeZone,
                       glucoseTargetRangeSchedule: settings.glucoseTargetRangeSchedule,
                       preMealTargetRange: settings.preMealTargetRange,
                       workoutTargetRange: settings.workoutTargetRange,
                       maximumBasalRatePerHour: settings.maximumBasalRatePerHour,
                       maximumBolus: settings.maximumBolus,
                       suspendThreshold: settings.suspendThreshold,
                       defaultRapidActingModel: settings.defaultRapidActingModel,
                       basalRateSchedule: settings.basalRateSchedule,
                       insulinSensitivitySchedule: settings.insulinSensitivitySchedule,
                       carbRatioSchedule: settings.carbRatioSchedule,
                       bloodGlucoseUnit: settings.bloodGlucoseUnit,
                       syncIdentifier: settings.syncIdentifier)
    }
}
