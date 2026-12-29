// SPDX-License-Identifier: AGPL-3.0-only
//
//  PreferencesStore.swift
//  TransistorCore
//
//  Port of org.y20k.transistor.helpers.PreferencesHelper.
//

import Foundation

public protocol PreferencesStoring: AnyObject {
    func loadRadioBrowserApiAddress() -> String
    func saveRadioBrowserApiAddress(_ address: String)
    func loadRadioBrowserClickOptIn() -> Bool
    func saveRadioBrowserClickOptIn(_ enabled: Bool)
    func loadThemeSelection() -> AppThemeMode
    func saveThemeSelection(_ mode: AppThemeMode)
    func loadDynamicColorsEnabled() -> Bool
    func saveDynamicColorsEnabled(_ enabled: Bool)
    func loadUserInterfaceTransparencyEffect() -> Bool
    func saveUserInterfaceTransparencyEffect(_ enabled: Bool)
    func loadTapAnyWherePlayback() -> Bool
    func saveTapAnyWherePlayback(_ enabled: Bool)
    func loadLargeBufferSize() -> Bool
    func saveLargeBufferSize(_ enabled: Bool)
    func loadBufferSizeMultiplier() -> Int
    func loadEditStationsEnabled() -> Bool
    func saveEditStationsEnabled(_ enabled: Bool)
    func loadEditStreamUrisEnabled() -> Bool
    func saveEditStreamUrisEnabled(_ enabled: Bool)
    func loadAllowLocalStreams() -> Bool
    func saveAllowLocalStreams(_ enabled: Bool)
    func loadLastUpdateCollection() -> Date
    func saveLastUpdateCollection(_ date: Date)
    func loadCollectionModificationDate() -> Date
    func saveCollectionModificationDate(_ date: Date)
    func loadCollectionSize() -> Int
    func saveCollectionSize(_ size: Int)
    func loadIsPlaying() -> Bool
    func saveIsPlaying(_ isPlaying: Bool)
    func loadSleepTimerRunning() -> Bool
    func saveSleepTimerRunning(_ isRunning: Bool)
    func loadLastPlayedStationPosition() -> Int
    func saveCurrentStationPosition(_ position: Int)
    func loadLastPlayedStationUuid() -> String
    func saveCurrentStationId(_ uuid: String)
    func loadPlayerState() -> PlayerState
    func savePlayerState(_ state: PlayerState)
    func loadMetadataHistory() -> [String]
    func saveMetadataHistory(_ history: [String])
    func loadStationListExpandedUuid() -> String
    func saveStationListExpandedUuid(_ uuid: String)
    func isHouseKeepingNecessary() -> Bool
    func saveHouseKeepingNecessaryState(_ state: Bool)
    func downloadOverMobile() -> Bool
    func saveDownloadOverMobile(_ enabled: Bool)
    func loadActiveDownloads() -> String
    func saveActiveDownloads(_ raw: String)
}

public final class UserDefaultsPreferencesStore: PreferencesStoring {
    private let defaults: UserDefaults

    public init(suiteName: String? = nil) {
        if let suite = suiteName, let d = UserDefaults(suiteName: suite) {
            self.defaults = d
        } else {
            self.defaults = .standard
        }
    }

    public func resetAll() {
        let keys = [
            "PREF_RADIO_BROWSER_API", "PREF_RADIO_BROWSER_CLICK_OPT_IN",
            "PREF_THEME_SELECTION", "PREF_DYNAMIC_COLORS",
            "PREF_USER_INTERFACE_TRANSPARENCY_EFFECT", "PREF_TAP_ANYWHERE_PLAYBACK",
            "PREF_LARGE_BUFFER_SIZE", "PREF_EDIT_STATIONS", "PREF_EDIT_STREAMS_URIS",
            "PREF_ALLOW_LOCAL_STREAMS", "PREF_LAST_UPDATE_COLLECTION",
            "PREF_COLLECTION_MODIFICATION_DATE", "PREF_COLLECTION_SIZE",
            "PREF_PLAYER_STATE_IS_PLAYING", "PREF_PLAYER_STATE_SLEEP_TIMER_RUNNING",
            "PREF_PLAYER_STATE_STATION_POSITION", "PREF_PLAYER_STATE_STATION_UUID",
            "PREF_PLAYER_METADATA_HISTORY", "PREF_STATION_LIST_EXPANDED_UUID",
            "PREF_ONE_TIME_HOUSEKEEPING_NECESSARY", "PREF_DOWNLOAD_OVER_MOBILE",
            "PREF_ACTIVE_DOWNLOADS"
        ]
        for key in keys {
            defaults.removeObject(forKey: key)
        }
    }

    public func loadRadioBrowserApiAddress() -> String {
        defaults.string(forKey: "PREF_RADIO_BROWSER_API") ?? TransistorKeys.radioBrowserApiDefault
    }

    public func saveRadioBrowserApiAddress(_ address: String) {
        defaults.set(address, forKey: "PREF_RADIO_BROWSER_API")
    }

    public func loadRadioBrowserClickOptIn() -> Bool {
        defaults.object(forKey: "PREF_RADIO_BROWSER_CLICK_OPT_IN") == nil
            ? true
            : defaults.bool(forKey: "PREF_RADIO_BROWSER_CLICK_OPT_IN")
    }

    public func saveRadioBrowserClickOptIn(_ enabled: Bool) {
        defaults.set(enabled, forKey: "PREF_RADIO_BROWSER_CLICK_OPT_IN")
    }

    public func loadThemeSelection() -> AppThemeMode {
        let raw = defaults.string(forKey: "PREF_THEME_SELECTION") ?? TransistorKeys.stateThemeFollowSystem
        return AppThemeMode(rawValue: raw) ?? .followSystem
    }

    public func saveThemeSelection(_ mode: AppThemeMode) {
        defaults.set(mode.rawValue, forKey: "PREF_THEME_SELECTION")
    }

    public func loadDynamicColorsEnabled() -> Bool {
        defaults.bool(forKey: "PREF_DYNAMIC_COLORS")
    }

    public func saveDynamicColorsEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: "PREF_DYNAMIC_COLORS")
    }

    public func loadUserInterfaceTransparencyEffect() -> Bool {
        defaults.bool(forKey: "PREF_USER_INTERFACE_TRANSPARENCY_EFFECT")
    }

    public func saveUserInterfaceTransparencyEffect(_ enabled: Bool) {
        defaults.set(enabled, forKey: "PREF_USER_INTERFACE_TRANSPARENCY_EFFECT")
    }

    public func loadTapAnyWherePlayback() -> Bool {
        defaults.bool(forKey: "PREF_TAP_ANYWHERE_PLAYBACK")
    }

    public func saveTapAnyWherePlayback(_ enabled: Bool) {
        defaults.set(enabled, forKey: "PREF_TAP_ANYWHERE_PLAYBACK")
    }

    public func loadLargeBufferSize() -> Bool {
        defaults.bool(forKey: "PREF_LARGE_BUFFER_SIZE")
    }

    public func saveLargeBufferSize(_ enabled: Bool) {
        defaults.set(enabled, forKey: "PREF_LARGE_BUFFER_SIZE")
    }

    public func loadBufferSizeMultiplier() -> Int {
        loadLargeBufferSize() ? TransistorKeys.largeBufferSizeMultiplier : 1
    }

    public func loadEditStationsEnabled() -> Bool {
        defaults.bool(forKey: "PREF_EDIT_STATIONS")
    }

    public func saveEditStationsEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: "PREF_EDIT_STATIONS")
    }

    public func loadEditStreamUrisEnabled() -> Bool {
        defaults.bool(forKey: "PREF_EDIT_STREAMS_URIS")
    }

    public func saveEditStreamUrisEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: "PREF_EDIT_STREAMS_URIS")
    }

    public func loadAllowLocalStreams() -> Bool {
        defaults.bool(forKey: "PREF_ALLOW_LOCAL_STREAMS")
    }

    public func saveAllowLocalStreams(_ enabled: Bool) {
        defaults.set(enabled, forKey: "PREF_ALLOW_LOCAL_STREAMS")
    }

    public func loadLastUpdateCollection() -> Date {
        if !trackingStateEnabled, let cached = runtimeLastUpdateCollection {
            return DateTimeHelper.convertFromRfc2822(cached)
        }
        return DateTimeHelper.convertFromRfc2822(defaults.string(forKey: "PREF_LAST_UPDATE_COLLECTION") ?? "")
    }

    public func saveLastUpdateCollection(_ date: Date) {
        let formatted = DateTimeHelper.convertToRfc2822(date)
        if trackingStateEnabled {
            defaults.set(formatted, forKey: "PREF_LAST_UPDATE_COLLECTION")
        } else {
            runtimeLastUpdateCollection = formatted
        }
    }

    public func loadCollectionModificationDate() -> Date {
        DateTimeHelper.convertFromRfc2822(defaults.string(forKey: "PREF_COLLECTION_MODIFICATION_DATE") ?? "")
    }

    public func saveCollectionModificationDate(_ date: Date) {
        defaults.set(DateTimeHelper.convertToRfc2822(date), forKey: "PREF_COLLECTION_MODIFICATION_DATE")
    }

    public func loadCollectionSize() -> Int {
        defaults.object(forKey: "PREF_COLLECTION_SIZE") == nil
            ? -1
            : defaults.integer(forKey: "PREF_COLLECTION_SIZE")
    }

    public func saveCollectionSize(_ size: Int) {
        defaults.set(size, forKey: "PREF_COLLECTION_SIZE")
    }

    public func loadIsPlaying() -> Bool {
        defaults.bool(forKey: "PREF_PLAYER_STATE_IS_PLAYING")
    }

    public func saveIsPlaying(_ isPlaying: Bool) {
        defaults.set(isPlaying, forKey: "PREF_PLAYER_STATE_IS_PLAYING")
    }

    public func loadSleepTimerRunning() -> Bool {
        defaults.bool(forKey: "PREF_PLAYER_STATE_SLEEP_TIMER_RUNNING")
    }

    public func saveSleepTimerRunning(_ isRunning: Bool) {
        defaults.set(isRunning, forKey: "PREF_PLAYER_STATE_SLEEP_TIMER_RUNNING")
    }

    public func loadLastPlayedStationPosition() -> Int {
        defaults.object(forKey: "PREF_PLAYER_STATE_STATION_POSITION") == nil
            ? -1
            : defaults.integer(forKey: "PREF_PLAYER_STATE_STATION_POSITION")
    }

    public func saveCurrentStationPosition(_ position: Int) {
        defaults.set(position, forKey: "PREF_PLAYER_STATE_STATION_POSITION")
    }

    public func loadLastPlayedStationUuid() -> String {
        defaults.string(forKey: "PREF_PLAYER_STATE_STATION_UUID") ?? ""
    }

    public func saveCurrentStationId(_ uuid: String) {
        defaults.set(uuid, forKey: "PREF_PLAYER_STATE_STATION_UUID")
    }

    public func loadPlayerState() -> PlayerState {
        PlayerState(
            stationPosition: loadLastPlayedStationPosition(),
            stationUuid: loadLastPlayedStationUuid(),
            isPlaying: loadIsPlaying(),
            sleepTimerRunning: loadSleepTimerRunning()
        )
    }

    public func savePlayerState(_ state: PlayerState) {
        defaults.set(state.stationPosition, forKey: "PREF_PLAYER_STATE_STATION_POSITION")
        defaults.set(state.stationUuid, forKey: "PREF_PLAYER_STATE_STATION_UUID")
        defaults.set(state.isPlaying, forKey: "PREF_PLAYER_STATE_IS_PLAYING")
        defaults.set(state.sleepTimerRunning, forKey: "PREF_PLAYER_STATE_SLEEP_TIMER_RUNNING")
    }

    public func loadMetadataHistory() -> [String] {
        guard let json = defaults.string(forKey: "PREF_PLAYER_METADATA_HISTORY"),
              let data = json.data(using: .utf8),
              let list = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return list
    }

    public func saveMetadataHistory(_ history: [String]) {
        if let data = try? JSONEncoder().encode(history),
           let json = String(data: data, encoding: .utf8) {
            defaults.set(json, forKey: "PREF_PLAYER_METADATA_HISTORY")
        }
    }

    public func loadStationListExpandedUuid() -> String {
        defaults.string(forKey: "PREF_STATION_LIST_EXPANDED_UUID") ?? ""
    }

    public func saveStationListExpandedUuid(_ uuid: String) {
        defaults.set(uuid, forKey: "PREF_STATION_LIST_EXPANDED_UUID")
    }

    public func isHouseKeepingNecessary() -> Bool {
        defaults.object(forKey: "PREF_ONE_TIME_HOUSEKEEPING_NECESSARY") == nil
            ? true
            : defaults.bool(forKey: "PREF_ONE_TIME_HOUSEKEEPING_NECESSARY")
    }

    public func saveHouseKeepingNecessaryState(_ state: Bool) {
        defaults.set(state, forKey: "PREF_ONE_TIME_HOUSEKEEPING_NECESSARY")
    }

    public func downloadOverMobile() -> Bool {
        defaults.bool(forKey: "PREF_DOWNLOAD_OVER_MOBILE")
    }

    public func saveDownloadOverMobile(_ enabled: Bool) {
        defaults.set(enabled, forKey: "PREF_DOWNLOAD_OVER_MOBILE")
    }

    public func loadActiveDownloads() -> String {
        defaults.string(forKey: "PREF_ACTIVE_DOWNLOADS") ?? "zero"
    }

    public func saveActiveDownloads(_ raw: String) {
        defaults.set(raw, forKey: "PREF_ACTIVE_DOWNLOADS")
    }

    /// Enables runtime state tracking after temporary preference snapshots were applied during launch.
    public func startTrackingState() {
        trackingStateEnabled = true
    }

    private var trackingStateEnabled = false
    private var runtimeLastUpdateCollection: String?
}

public final class InMemoryPreferencesStore: PreferencesStoring {
    public var radioBrowserApi = TransistorKeys.radioBrowserApiDefault
    public var radioBrowserClickOptIn = true
    public var themeSelection: AppThemeMode = .followSystem
    public var dynamicColorsEnabled = false
    public var transparencyEffect = false
    public var tapAnywherePlayback = false
    public var largeBufferSize = false
    public var editStationsEnabled = false
    public var editStreamUrisEnabled = false
    public var allowLocalStreams = false
    public var lastUpdateCollection = TransistorKeys.defaultDate
    public var collectionModificationDate = TransistorKeys.defaultDate
    public var collectionSize = -1
    public var isPlaying = false
    public var sleepTimerRunning = false
    public var lastStationPosition = -1
    public var lastStationUuid = ""
    public var metadataHistory: [String] = []
    public var expandedStationUuid = ""
    public var housekeepingNecessary = true
    public var downloadOverMobileFlag = false
    public var activeDownloads = "zero"

    public init() {}

    public func loadRadioBrowserApiAddress() -> String { radioBrowserApi }
    public func saveRadioBrowserApiAddress(_ address: String) { radioBrowserApi = address }
    public func loadRadioBrowserClickOptIn() -> Bool { radioBrowserClickOptIn }
    public func saveRadioBrowserClickOptIn(_ enabled: Bool) { radioBrowserClickOptIn = enabled }
    public func loadThemeSelection() -> AppThemeMode { themeSelection }
    public func saveThemeSelection(_ mode: AppThemeMode) { themeSelection = mode }
    public func loadDynamicColorsEnabled() -> Bool { dynamicColorsEnabled }
    public func saveDynamicColorsEnabled(_ enabled: Bool) { dynamicColorsEnabled = enabled }
    public func loadUserInterfaceTransparencyEffect() -> Bool { transparencyEffect }
    public func saveUserInterfaceTransparencyEffect(_ enabled: Bool) { transparencyEffect = enabled }
    public func loadTapAnyWherePlayback() -> Bool { tapAnywherePlayback }
    public func saveTapAnyWherePlayback(_ enabled: Bool) { tapAnywherePlayback = enabled }
    public func loadLargeBufferSize() -> Bool { largeBufferSize }
    public func saveLargeBufferSize(_ enabled: Bool) { largeBufferSize = enabled }
    public func loadBufferSizeMultiplier() -> Int { largeBufferSize ? TransistorKeys.largeBufferSizeMultiplier : 1 }
    public func loadEditStationsEnabled() -> Bool { editStationsEnabled }
    public func saveEditStationsEnabled(_ enabled: Bool) { editStationsEnabled = enabled }
    public func loadEditStreamUrisEnabled() -> Bool { editStreamUrisEnabled }
    public func saveEditStreamUrisEnabled(_ enabled: Bool) { editStreamUrisEnabled = enabled }
    public func loadAllowLocalStreams() -> Bool { allowLocalStreams }
    public func saveAllowLocalStreams(_ enabled: Bool) { allowLocalStreams = enabled }
    public func loadLastUpdateCollection() -> Date { lastUpdateCollection }
    public func saveLastUpdateCollection(_ date: Date) { lastUpdateCollection = date }
    public func loadCollectionModificationDate() -> Date { collectionModificationDate }
    public func saveCollectionModificationDate(_ date: Date) { collectionModificationDate = date }
    public func loadCollectionSize() -> Int { collectionSize }
    public func saveCollectionSize(_ size: Int) { collectionSize = size }
    public func loadIsPlaying() -> Bool { isPlaying }
    public func saveIsPlaying(_ isPlaying: Bool) { self.isPlaying = isPlaying }
    public func loadSleepTimerRunning() -> Bool { sleepTimerRunning }
    public func saveSleepTimerRunning(_ isRunning: Bool) { sleepTimerRunning = isRunning }
    public func loadLastPlayedStationPosition() -> Int { lastStationPosition }
    public func saveCurrentStationPosition(_ position: Int) { lastStationPosition = position }
    public func loadLastPlayedStationUuid() -> String { lastStationUuid }
    public func saveCurrentStationId(_ uuid: String) { lastStationUuid = uuid }
    public func loadPlayerState() -> PlayerState {
        PlayerState(stationPosition: lastStationPosition, stationUuid: lastStationUuid, isPlaying: isPlaying, sleepTimerRunning: sleepTimerRunning)
    }
    public func savePlayerState(_ state: PlayerState) {
        lastStationPosition = state.stationPosition
        lastStationUuid = state.stationUuid
        isPlaying = state.isPlaying
        sleepTimerRunning = state.sleepTimerRunning
    }
    public func loadMetadataHistory() -> [String] { metadataHistory }
    public func saveMetadataHistory(_ history: [String]) { metadataHistory = history }
    public func loadStationListExpandedUuid() -> String { expandedStationUuid }
    public func saveStationListExpandedUuid(_ uuid: String) { expandedStationUuid = uuid }
    public func isHouseKeepingNecessary() -> Bool { housekeepingNecessary }
    public func saveHouseKeepingNecessaryState(_ state: Bool) { housekeepingNecessary = state }
    public func downloadOverMobile() -> Bool { downloadOverMobileFlag }
    public func saveDownloadOverMobile(_ enabled: Bool) { downloadOverMobileFlag = enabled }
    public func loadActiveDownloads() -> String { activeDownloads }
    public func saveActiveDownloads(_ raw: String) { activeDownloads = raw }
}

/// Runtime-scoped preference wrapper that tracks ephemeral lastUpdateCollection rate-guard
/// timestamps in memory while delegating all persisted preferences to `base`.
public final class RuntimePreferencesStore: PreferencesStoring {
    private let base: PreferencesStoring
    public var runtimeLastUpdateCollection: Date?

    public init(base: PreferencesStoring) {
        self.base = base
    }

    public func loadRadioBrowserApiAddress() -> String { base.loadRadioBrowserApiAddress() }
    public func saveRadioBrowserApiAddress(_ address: String) { base.saveRadioBrowserApiAddress(address) }
    public func loadRadioBrowserClickOptIn() -> Bool { base.loadRadioBrowserClickOptIn() }
    public func saveRadioBrowserClickOptIn(_ enabled: Bool) { base.saveRadioBrowserClickOptIn(enabled) }
    public func loadThemeSelection() -> AppThemeMode { base.loadThemeSelection() }
    public func saveThemeSelection(_ mode: AppThemeMode) { base.saveThemeSelection(mode) }
    public func loadDynamicColorsEnabled() -> Bool { base.loadDynamicColorsEnabled() }
    public func saveDynamicColorsEnabled(_ enabled: Bool) { base.saveDynamicColorsEnabled(enabled) }
    public func loadUserInterfaceTransparencyEffect() -> Bool { base.loadUserInterfaceTransparencyEffect() }
    public func saveUserInterfaceTransparencyEffect(_ enabled: Bool) { base.saveUserInterfaceTransparencyEffect(enabled) }
    public func loadTapAnyWherePlayback() -> Bool { base.loadTapAnyWherePlayback() }
    public func saveTapAnyWherePlayback(_ enabled: Bool) { base.saveTapAnyWherePlayback(enabled) }
    public func loadLargeBufferSize() -> Bool { base.loadLargeBufferSize() }
    public func saveLargeBufferSize(_ enabled: Bool) { base.saveLargeBufferSize(enabled) }
    public func loadBufferSizeMultiplier() -> Int { base.loadBufferSizeMultiplier() }
    public func loadEditStationsEnabled() -> Bool { base.loadEditStationsEnabled() }
    public func saveEditStationsEnabled(_ enabled: Bool) { base.saveEditStationsEnabled(enabled) }
    public func loadEditStreamUrisEnabled() -> Bool { base.loadEditStreamUrisEnabled() }
    public func saveEditStreamUrisEnabled(_ enabled: Bool) { base.saveEditStreamUrisEnabled(enabled) }
    public func loadAllowLocalStreams() -> Bool { base.loadAllowLocalStreams() }
    public func saveAllowLocalStreams(_ enabled: Bool) { base.saveAllowLocalStreams(enabled) }

    public func loadLastUpdateCollection() -> Date {
        runtimeLastUpdateCollection ?? base.loadLastUpdateCollection()
    }

    public func saveLastUpdateCollection(_ date: Date) {
        runtimeLastUpdateCollection = date
    }

    public func loadCollectionModificationDate() -> Date { base.loadCollectionModificationDate() }
    public func saveCollectionModificationDate(_ date: Date) { base.saveCollectionModificationDate(date) }
    public func loadCollectionSize() -> Int { base.loadCollectionSize() }
    public func saveCollectionSize(_ size: Int) { base.saveCollectionSize(size) }
    public func loadIsPlaying() -> Bool { base.loadIsPlaying() }
    public func saveIsPlaying(_ isPlaying: Bool) { base.saveIsPlaying(isPlaying) }
    public func loadSleepTimerRunning() -> Bool { base.loadSleepTimerRunning() }
    public func saveSleepTimerRunning(_ isRunning: Bool) { base.saveSleepTimerRunning(isRunning) }
    public func loadLastPlayedStationPosition() -> Int { base.loadLastPlayedStationPosition() }
    public func saveCurrentStationPosition(_ position: Int) { base.saveCurrentStationPosition(position) }
    public func loadLastPlayedStationUuid() -> String { base.loadLastPlayedStationUuid() }
    public func saveCurrentStationId(_ uuid: String) { base.saveCurrentStationId(uuid) }
    public func loadPlayerState() -> PlayerState { base.loadPlayerState() }
    public func savePlayerState(_ state: PlayerState) { base.savePlayerState(state) }
    public func loadMetadataHistory() -> [String] { base.loadMetadataHistory() }
    public func saveMetadataHistory(_ history: [String]) { base.saveMetadataHistory(history) }
    public func loadStationListExpandedUuid() -> String { base.loadStationListExpandedUuid() }
    public func saveStationListExpandedUuid(_ uuid: String) { base.saveStationListExpandedUuid(uuid) }
    public func isHouseKeepingNecessary() -> Bool { base.isHouseKeepingNecessary() }
    public func saveHouseKeepingNecessaryState(_ state: Bool) { base.saveHouseKeepingNecessaryState(state) }
    public func downloadOverMobile() -> Bool { base.downloadOverMobile() }
    public func saveDownloadOverMobile(_ enabled: Bool) { base.saveDownloadOverMobile(enabled) }
    public func loadActiveDownloads() -> String { base.loadActiveDownloads() }
    public func saveActiveDownloads(_ raw: String) { base.saveActiveDownloads(raw) }
}
