// SPDX-License-Identifier: AGPL-3.0-only
//
//  CollectionCoordinator.swift
//  TransistorCore
//
//  Central observable ViewModel / state coordinator combining CollectionViewModel,
//  BaseMainActivity, BasePlayerService, MainFragment, and SettingsFragment logic.
//

import Foundation
import Combine

public final class CollectionCoordinator: ObservableObject {
    @Published public private(set) var collection: Collection
    @Published public private(set) var playbackStatus: PlaybackStatus = .idle
    @Published public private(set) var currentlyPlayingStationUuid: String?
    @Published public private(set) var currentMetadata: String = ""
    @Published public private(set) var metadataHistory: [String] = []
    @Published public private(set) var metadataHistoryIndex: Int = 0
    @Published public private(set) var playerState: PlayerState = PlayerState()
    @Published public private(set) var sleepTimerRemaining: TimeInterval = 0
    @Published public private(set) var sleepTimerRunning: Bool = false
    @Published public private(set) var isManagingImages: Bool = false
    @Published public var toastMessage: String?
    @Published public private(set) var lastDeletedStation: (station: Station, index: Int)?

    // Settings (sync with PreferencesStoring)
    @Published public var themeMode: AppThemeMode
    @Published public var dynamicColorsEnabled: Bool
    @Published public var transparencyEffectEnabled: Bool
    @Published public var tapAnywherePlaybackEnabled: Bool
    @Published public var largeBufferEnabled: Bool
    @Published public var editStationsEnabled: Bool
    @Published public var editStreamUrisEnabled: Bool
    @Published public var allowLocalStreamsEnabled: Bool
    @Published public var radioBrowserClickOptIn: Bool

    public let preferences: PreferencesStoring
    public let store: CollectionStorageProtocol
    public let radioBrowser: RadioBrowserServiceProtocol
    public let probeService: StreamProbingProtocol
    public let imageService: StationImageProcessingProtocol
    public let player: AudioPlayerProtocol
    public let sleepTimer: SleepTimer
    public let metadataHistoryStore: MetadataHistoryStore

    public init(
        preferences: PreferencesStoring,
        store: CollectionStorageProtocol,
        radioBrowser: RadioBrowserServiceProtocol,
        probeService: StreamProbingProtocol,
        imageService: StationImageProcessingProtocol = StationImageService(),
        player: AudioPlayerProtocol = AVStreamPlayer(),
        sleepTimerClock: SleepTimerClock = RealSleepTimerClock()
    ) {
        self.preferences = preferences
        self.store = store
        self.radioBrowser = radioBrowser
        self.probeService = probeService
        self.imageService = imageService
        self.player = player
        self.sleepTimer = SleepTimer(preferences: preferences, clock: sleepTimerClock)
        self.metadataHistoryStore = MetadataHistoryStore(preferences: preferences)

        // Initialize settings from preferences
        self.themeMode = preferences.loadThemeSelection()
        self.dynamicColorsEnabled = preferences.loadDynamicColorsEnabled()
        self.transparencyEffectEnabled = preferences.loadUserInterfaceTransparencyEffect()
        self.tapAnywherePlaybackEnabled = preferences.loadTapAnyWherePlayback()
        self.largeBufferEnabled = preferences.loadLargeBufferSize()
        self.editStationsEnabled = preferences.loadEditStationsEnabled()
        self.editStreamUrisEnabled = preferences.loadEditStreamUrisEnabled()
        self.allowLocalStreamsEnabled = preferences.loadAllowLocalStreams()
        self.radioBrowserClickOptIn = preferences.loadRadioBrowserClickOptIn()

        self.playerState = preferences.loadPlayerState()
        self.collection = store.loadCollection()
        self.metadataHistory = metadataHistoryStore.allEntries
        self.metadataHistoryIndex = max(0, metadataHistoryStore.allEntries.count - 1)

        self.player.bufferMultiplier = preferences.loadBufferSizeMultiplier()
        self.player.allowLocalStreams = preferences.loadAllowLocalStreams()
        self.player.delegate = self

        self.sleepTimer.onTick = { [weak self] remaining, isRunning in
            let update = {
                self?.sleepTimerRemaining = remaining
                self?.sleepTimerRunning = isRunning
                self?.playerState.sleepTimerRunning = isRunning
            }
            if Thread.isMainThread {
                update()
            } else {
                DispatchQueue.main.async(execute: update)
            }
        }
        self.sleepTimer.onExpire = { [weak self] in
            let expire = {
                self?.pausePlayback()
                self?.showToast("Sleep timer finished.")
            }
            if Thread.isMainThread {
                expire()
            } else {
                DispatchQueue.main.async(execute: expire)
            }
        }

        // Restore cached metadata history default
        if let latest = metadataHistoryStore.latestEntry {
            self.currentMetadata = latest
        }
    }

    public var currentStation: Station? {
        if let uuid = currentlyPlayingStationUuid, let s = collection.station(withUuid: uuid) {
            return s
        }
        let pos = playerState.stationPosition
        if pos >= 0 && pos < collection.stations.count {
            return collection.stations[pos]
        }
        return collection.stations.first
    }

    public var isPlaying: Bool {
        playbackStatus == .playing || playbackStatus == .buffering
    }

    public func showToast(_ message: String) {
        toastMessage = message
    }

    // MARK: - Collection CRUD

    /// Checks whether a station with the same active stream URI or remoteStationLocation is not yet present.
    public func isNewStation(_ station: Station) -> Bool {
        let uri = station.getStreamUri()
        for existing in collection.stations {
            if !uri.isEmpty && existing.getStreamUri() == uri {
                return false
            }
            if !station.remoteStationLocation.isEmpty && existing.remoteStationLocation == station.remoteStationLocation {
                return false
            }
        }
        return true
    }

    /// Adds a new station after validity & duplicate checks (matches CollectionHelper.addStation).
    @discardableResult
    public func addStation(_ station: Station) -> Bool {
        var candidate = station
        if !candidate.isValid {
            if candidate.streamContent == TransistorKeys.mimeTypeUnsupported || candidate.streamContent.isEmpty {
                candidate.streamContent = TransistorKeys.mimeTypeMpeg
            }
            if candidate.modificationDate == TransistorKeys.defaultDate {
                candidate.modificationDate = Date()
            }
            if candidate.name.isEmpty, let firstUri = candidate.streamUris.first {
                candidate.name = firstUri
            }
        }

        guard !candidate.name.isEmpty, !candidate.getStreamUri().isEmpty else {
            showToast("Station is not valid.")
            return false
        }

        guard isNewStation(candidate) else {
            showToast("Duplicate station.")
            return false
        }

        let previousPlayingUuid = currentlyPlayingStationUuid
        collection.stations.append(candidate)
        collection = collection.sorted()
        persistCollection()

        // Re-sync currentlyPlayingStationUuid to new position
        if let prevUuid = previousPlayingUuid {
            currentlyPlayingStationUuid = prevUuid
            if let idx = collection.stationIndex(forUuid: prevUuid) {
                playerState.stationPosition = idx
                playerState.stationUuid = prevUuid
            }
        } else if playerState.stationPosition < 0 && !collection.stations.isEmpty {
            playerState.stationPosition = 0
            playerState.stationUuid = collection.stations[0].uuid
        }

        if !candidate.remoteImageLocation.isEmpty {
            Task { await refreshStationImage(forUuid: candidate.uuid, urlString: candidate.remoteImageLocation, markManuallySet: false) }
        }
        return true
    }

    /// Updates station name, stream URI, and/or stream content (matches CollectionAdapter.saveStation).
    public func updateStation(
        uuid: String,
        newName: String,
        newStreamUri: String? = nil,
        newStreamContent: String? = nil,
        markNameManuallySet: Bool = true
    ) {
        guard let idx = collection.stationIndex(forUuid: uuid) else { return }
        let trimmedName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        var station = collection.stations[idx]
        station.modificationDate = Date()

        if !trimmedName.isEmpty {
            station.name = trimmedName
            station.nameManuallySet = markNameManuallySet
        }
        if let uri = newStreamUri?.trimmingCharacters(in: .whitespacesAndNewlines), !uri.isEmpty {
            let streamIdx = station.stream < station.streamUris.count ? station.stream : 0
            if station.streamUris.isEmpty {
                station.streamUris = [uri]
            } else {
                station.streamUris[streamIdx] = uri
            }
        }
        if let content = newStreamContent, !content.isEmpty {
            station.streamContent = content
        }
        collection.stations[idx] = station
        collection = collection.sorted()
        syncPlayerPositionForCurrentStation()
        persistCollection()
    }

    /// Toggles starred status and re-sorts collection (matches CollectionAdapter.toggleStarredStation).
    public func toggleStarredStation(uuid: String) {
        guard let idx = collection.stationIndex(forUuid: uuid) else { return }
        collection.stations[idx].starred.toggle()
        collection.stations[idx].modificationDate = Date()
        collection = collection.sorted()
        syncPlayerPositionForCurrentStation()
        persistCollection()
    }

    /// Deletes a station at the given UUID, cleans up cached images, and saves snapshot for Undo.
    public func deleteStation(uuid: String) {
        guard let idx = collection.stationIndex(forUuid: uuid) else { return }
        let removed = collection.stations.remove(at: idx)
        lastDeletedStation = (removed, idx)

        if currentlyPlayingStationUuid == uuid {
            pausePlayback()
            currentlyPlayingStationUuid = nil
        }

        store.deleteStationImages(for: [uuid])
        syncPlayerPositionForCurrentStation()
        persistCollection()
        showToast("Removed \(removed.name)")
    }

    /// Restores the most recently deleted station (Undo banner action).
    public func undoLastDelete() {
        guard let deleted = lastDeletedStation else { return }
        let insertIndex = max(0, min(deleted.index, collection.stations.count))
        if isNewStation(deleted.station) {
            collection.stations.insert(deleted.station, at: insertIndex)
            collection = collection.sorted()
            syncPlayerPositionForCurrentStation()
            persistCollection()
            showToast("Restored \(deleted.station.name)")
        }
        lastDeletedStation = nil
    }

    public func dismissUndo() {
        lastDeletedStation = nil
    }

    /// Sets a custom station image from picked image data (matches CollectionHelper.setStationImageWithStationUuid).
    public func setCustomStationImage(uuid: String, imageData: Data) {
        guard let idx = collection.stationIndex(forUuid: uuid),
              let processed = imageService.processImageData(imageData) else {
            showToast("Unable to load image.")
            return
        }
        applyProcessedImage(processed, toStationAt: idx, markManuallySet: true)
        persistCollection()
    }

    /// Refreshes a station's image from its remoteImageLocation.
    public func refreshStationImage(forUuid uuid: String, urlString: String, markManuallySet: Bool = false) async {
        let targetURL = urlString.isEmpty
            ? (collection.station(withUuid: uuid)?.remoteImageLocation ?? "")
            : urlString
        guard !targetURL.isEmpty else { return }
        if let processed = await imageService.downloadAndProcessImage(from: targetURL),
           let idx = collection.stationIndex(forUuid: uuid) {
            applyProcessedImage(processed, toStationAt: idx, markManuallySet: markManuallySet)
            persistCollection()
        }
    }

    /// Refreshes images for all non-manually-set stations (Settings -> Update Station Images).
    public func updateAllStationImages() async {
        isManagingImages = true
        defer { isManagingImages = false }
        preferences.saveLastUpdateCollection(Date())
        let candidates = collection.stations.filter { !$0.imageManuallySet && !$0.remoteImageLocation.isEmpty }
        for station in candidates {
            await refreshStationImage(forUuid: station.uuid, urlString: station.remoteImageLocation, markManuallySet: false)
        }
        showToast("Station images updated.")
    }

    private func applyProcessedImage(_ processed: ProcessedStationImage, toStationAt idx: Int, markManuallySet: Bool) {
        let uuid = collection.stations[idx].uuid
        let largePath = store.saveStationImage(stationUuid: uuid, imageData: processed.largeImageData, small: false)
        let smallPath = store.saveStationImage(stationUuid: uuid, imageData: processed.smallImageData, small: true)
        collection.stations[idx].image = largePath ?? ""
        collection.stations[idx].smallImage = smallPath ?? ""
        collection.stations[idx].imageColor = processed.mainColorARGB
        collection.stations[idx].imageManuallySet = markManuallySet
        collection.stations[idx].modificationDate = Date()
    }

    // MARK: - Playback

    public func togglePlayback(for station: Station) {
        if let uuid = currentlyPlayingStationUuid, uuid == station.uuid, isPlaying {
            pausePlayback()
        } else {
            startPlayback(for: station)
        }
    }

    public func startPlayback(for station: Station) {
        if !allowLocalStreamsEnabled && StreamURLValidator.isLocalNetworkURL(station.getStreamUri()) {
            showToast("Can't connect. Local stream? Turn on Allow Local Streams in Settings.")
            return
        }
        if let idx = collection.stationIndex(forUuid: station.uuid) {
            playerState.stationPosition = idx
        }
        playerState.stationUuid = station.uuid
        currentlyPlayingStationUuid = station.uuid
        currentMetadata = station.name
        metadataHistoryStore.record(station.name)
        syncMetadataHistory()

        let artwork = store.loadStationImageData(for: station, small: true)
        player.bufferMultiplier = preferences.loadBufferSizeMultiplier()
        player.allowLocalStreams = allowLocalStreamsEnabled
        player.play(station: station, artworkData: artwork)

        preferences.saveIsPlaying(true)
        preferences.saveCurrentStationPosition(playerState.stationPosition)
        preferences.saveCurrentStationId(station.uuid)
        playerState.isPlaying = true

        // Resume sleep timer if there was remaining time (matches BasePlayerService.onIsPlayingChanged)
        if sleepTimerRunning && sleepTimerRemaining > 0 {
            sleepTimer.resumeIfNeeded()
        }

        // Optional anonymous Radio-Browser click statistic
        if !station.radioBrowserStationUuid.isEmpty && radioBrowserClickOptIn {
            let rbUuid = station.radioBrowserStationUuid
            let service = radioBrowser
            Task.detached(priority: .utility) {
                await service.clickStation(stationUuid: rbUuid)
            }
        }

        persistPlaybackState()
    }

    public func pausePlayback() {
        player.pause()
        playbackStatus = .paused
        playerState.isPlaying = false
        preferences.saveIsPlaying(false)
        sleepTimer.pause()
        persistPlaybackState()
    }

    public func stopPlayback() {
        player.stop()
        playbackStatus = .idle
        currentlyPlayingStationUuid = nil
        playerState.isPlaying = false
        preferences.saveIsPlaying(false)
        persistPlaybackState()
    }

    public func playNextStation() {
        guard !collection.stations.isEmpty else { return }
        let currentPos = currentStationPositionInCollection()
        let nextPos = (currentPos + 1) % collection.stations.count
        startPlayback(for: collection.stations[nextPos])
    }

    public func playPreviousStation() {
        guard !collection.stations.isEmpty else { return }
        let currentPos = currentStationPositionInCollection()
        let prevPos = (currentPos - 1 + collection.stations.count) % collection.stations.count
        startPlayback(for: collection.stations[prevPos])
    }

    private func currentStationPositionInCollection() -> Int {
        if let uuid = currentlyPlayingStationUuid, let idx = collection.stationIndex(forUuid: uuid) {
            return idx
        }
        if playerState.stationPosition >= 0 && playerState.stationPosition < collection.stations.count {
            return playerState.stationPosition
        }
        return 0
    }

    // MARK: - Sleep Timer

    public func startOrExtendSleepTimer() {
        guard isPlaying else {
            showToast("Please start playback first.")
            return
        }
        sleepTimer.start(extendingBy: SleepTimer.defaultDuration)
        playerState.sleepTimerRunning = true
        sleepTimerRemaining = sleepTimer.remainingTime
        sleepTimerRunning = true
    }

    public func cancelSleepTimer() {
        sleepTimer.cancel()
        sleepTimerRemaining = 0
        sleepTimerRunning = false
        playerState.sleepTimerRunning = false
    }

    // MARK: - Metadata History Navigation

    public func nextMetadataEntry() {
        if let entry = metadataHistoryStore.next() {
            metadataHistoryIndex = metadataHistoryStore.currentIndex
            currentMetadata = entry
        }
    }

    public func previousMetadataEntry() {
        if let entry = metadataHistoryStore.previous() {
            metadataHistoryIndex = metadataHistoryStore.currentIndex
            currentMetadata = entry
        }
    }

    public var metadataHistoryClipboardText: String {
        metadataHistoryStore.formattedClipboardText()
    }

    // MARK: - Settings Mutations

    public func setThemeMode(_ mode: AppThemeMode) {
        themeMode = mode
        preferences.saveThemeSelection(mode)
    }

    public func setDynamicColors(_ enabled: Bool) {
        dynamicColorsEnabled = enabled
        preferences.saveDynamicColorsEnabled(enabled)
    }

    public func setTransparencyEffect(_ enabled: Bool) {
        transparencyEffectEnabled = enabled
        preferences.saveUserInterfaceTransparencyEffect(enabled)
    }

    public func setTapAnywherePlayback(_ enabled: Bool) {
        tapAnywherePlaybackEnabled = enabled
        preferences.saveTapAnyWherePlayback(enabled)
    }

    public func setLargeBufferEnabled(_ enabled: Bool) {
        largeBufferEnabled = enabled
        preferences.saveLargeBufferSize(enabled)
        player.bufferMultiplier = preferences.loadBufferSizeMultiplier()
    }

    public func setEditStationsEnabled(_ enabled: Bool) {
        editStationsEnabled = enabled
        preferences.saveEditStationsEnabled(enabled)
        if !enabled {
            editStreamUrisEnabled = false
            preferences.saveEditStreamUrisEnabled(false)
        }
    }

    public func setEditStreamUrisEnabled(_ enabled: Bool) {
        guard editStationsEnabled else {
            editStreamUrisEnabled = false
            preferences.saveEditStreamUrisEnabled(false)
            return
        }
        editStreamUrisEnabled = enabled
        preferences.saveEditStreamUrisEnabled(enabled)
    }

    public func setAllowLocalStreams(_ enabled: Bool) {
        allowLocalStreamsEnabled = enabled
        preferences.saveAllowLocalStreams(enabled)
        player.allowLocalStreams = enabled
    }

    public func setRadioBrowserClickOptIn(_ enabled: Bool) {
        radioBrowserClickOptIn = enabled
        preferences.saveRadioBrowserClickOptIn(enabled)
    }

    // MARK: - Backup / Restore / Import / Export

    public func exportM3UString() -> String {
        M3UParser.exportM3U(collection: collection)
    }

    @discardableResult
    public func importM3UText(_ text: String, replaceExisting: Bool = false) -> Int {
        let parsed = M3UParser.parseStations(text: text)
        return mergeImportedStations(parsed, replaceExisting: replaceExisting)
    }

    @discardableResult
    public func importPlaylistFileData(_ data: Data, fileName: String, replaceExisting: Bool = false) -> Int {
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            return 0
        }
        let parsed = StationURLFactory.createStationsFromLocalPlaylist(content: text, fileName: fileName)
        return mergeImportedStations(parsed, replaceExisting: replaceExisting)
    }

    private func mergeImportedStations(_ parsed: [Station], replaceExisting: Bool) -> Int {
        if replaceExisting {
            let previousPlaying = currentlyPlayingStationUuid
            pausePlayback()
            collection = Collection(stations: parsed, modificationDate: Date()).sorted()
            if let prev = previousPlaying, collection.station(withUuid: prev) != nil {
                currentlyPlayingStationUuid = prev
            } else {
                currentlyPlayingStationUuid = nil
            }
            syncPlayerPositionForCurrentStation()
            persistCollection()
            return parsed.count
        } else {
            var inserted = 0
            for station in parsed {
                if isNewStation(station) {
                    var normalized = station
                    if normalized.modificationDate == TransistorKeys.defaultDate {
                        normalized.modificationDate = Date()
                    }
                    if normalized.streamContent == TransistorKeys.mimeTypeUnsupported || normalized.streamContent.isEmpty {
                        normalized.streamContent = TransistorKeys.mimeTypeMpeg
                    }
                    collection.stations.append(normalized)
                    inserted += 1
                }
            }
            if inserted > 0 {
                collection = collection.sorted()
                syncPlayerPositionForCurrentStation()
                persistCollection()
            }
            return inserted
        }
    }

    public func createBackupArchiveData() throws -> Data {
        persistCollection()
        return try BackupArchiveService.createBackupArchive(store: store)
    }

    @discardableResult
    public func restoreBackupArchiveData(_ data: Data) throws -> Int {
        pausePlayback()
        let rootDir = store.rootDirectory
        let count = try BackupArchiveService.restoreBackupArchive(data, into: rootDir)
        collection = store.loadCollection()
        currentlyPlayingStationUuid = nil
        syncPlayerPositionForCurrentStation()
        return count
    }

    public func updateCollectionFromServers() async {
        let updater = StationUpdater(
            radioBrowser: radioBrowser,
            probeService: probeService,
            preferences: preferences
        )
        let (updated, outcome) = await updater.updateCollection(collection)
        collection = updated
        persistCollection()
        showToast("Updated \(outcome.updatedCount) stations.")
    }

    // MARK: - Persistence Helpers

    private func persistCollection() {
        _ = store.saveCollection(collection, lastSave: Date())
    }

    private func persistPlaybackState() {
        if !collection.stations.isEmpty {
            var mutable = collection
            let activeUuid = currentlyPlayingStationUuid ?? ""
            for i in mutable.stations.indices {
                mutable.stations[i].isPlaying = (mutable.stations[i].uuid == activeUuid) && isPlaying
            }
            collection = mutable
            _ = store.saveCollection(collection, lastSave: collection.modificationDate)
        }
        preferences.savePlayerState(playerState)
    }

    private func syncPlayerPositionForCurrentStation() {
        if let uuid = currentlyPlayingStationUuid, let idx = collection.stationIndex(forUuid: uuid) {
            playerState.stationPosition = idx
            playerState.stationUuid = uuid
        } else if playerState.stationPosition >= collection.stations.count {
            playerState.stationPosition = max(0, collection.stations.count - 1)
            playerState.stationUuid = collection.stations.isEmpty ? "" : collection.stations[playerState.stationPosition].uuid
        }
    }

    private func syncMetadataHistory() {
        metadataHistory = metadataHistoryStore.allEntries
        metadataHistoryIndex = metadataHistoryStore.currentIndex
    }
}

extension CollectionCoordinator: AudioPlayerDelegate {
    public func audioPlayerDidChangeStatus(_ status: PlaybackStatus) {
        self.playbackStatus = status
        let playing = (status == .playing || status == .buffering)
        self.playerState.isPlaying = playing
        preferences.saveIsPlaying(playing)
        if status == .playing, let station = currentStation {
            let artwork = store.loadStationImageData(for: station, small: true)
            player.updateNowPlaying(station: station, trackTitle: currentMetadata, artworkData: artwork)
        }
    }

    public func audioPlayerDidUpdateMetadata(_ metadata: String) {
        let recorded = metadataHistoryStore.record(metadata) ?? metadata
        currentMetadata = recorded
        syncMetadataHistory()
        preferences.saveMetadataHistory(metadataHistoryStore.allEntries)
        if let station = currentStation {
            let artwork = store.loadStationImageData(for: station, small: true)
            player.updateNowPlaying(station: station, trackTitle: recorded, artworkData: artwork)
        }
    }

    public func audioPlayerDidFailWithError(_ message: String, retryCount: Int) {
        if retryCount == 0 || retryCount > TransistorKeys.defaultMaxReconnectionCount {
            playbackStatus = .error
            showToast(message)
        }
    }

    public func audioPlayerDidAdvanceToNextStation() {
        playNextStation()
    }

    public func audioPlayerDidAdvanceToPreviousStation() {
        playPreviousStation()
    }
}
