// SPDX-License-Identifier: AGPL-3.0-only
//
//  CoordinatorTests.swift
//  TransistorTests
//
//  End-to-end integration tests for CollectionCoordinator: station CRUD,
//  starring/sorting, delete/undo, playback state machine, sleep timer,
//  settings persistence, M3U import/export, and ZIP backup/restore.
//

import XCTest
@testable import TransistorCore

final class MockAudioPlayer: AudioPlayerProtocol {
    weak var delegate: AudioPlayerDelegate?
    private(set) var status: PlaybackStatus = .idle
    private(set) var currentlyPlayingStationUuid: String?
    var bufferMultiplier: Int = 1
    var allowLocalStreams: Bool = true
    var playedStations: [Station] = []
    var pauseCount: Int = 0
    var stopCount: Int = 0
    var lastNowPlaying: NowPlayingInfo?

    func play(station: Station, artworkData: Data?) {
        playedStations.append(station)
        currentlyPlayingStationUuid = station.uuid
        status = .playing
        delegate?.audioPlayerDidChangeStatus(.playing)
    }

    func pause() {
        pauseCount += 1
        status = .paused
        delegate?.audioPlayerDidChangeStatus(.paused)
    }

    func stop() {
        stopCount += 1
        status = .idle
        currentlyPlayingStationUuid = nil
        delegate?.audioPlayerDidChangeStatus(.idle)
    }

    func togglePlayPause(station: Station, artworkData: Data?) {
        if status == .playing && currentlyPlayingStationUuid == station.uuid {
            pause()
        } else {
            play(station: station, artworkData: artworkData)
        }
    }

    func updateNowPlaying(station: Station, trackTitle: String, artworkData: Data?) {
        lastNowPlaying = NowPlayingInfo(
            stationName: station.name,
            trackTitle: trackTitle,
            streamingURL: station.getStreamUri(),
            stationUuid: station.uuid,
            artworkData: artworkData
        )
    }
}

final class MockNetworkMonitor: NetworkMonitoringProtocol {
    var isConnected: Bool
    var connectionType: NetworkConnectionType
    var onStatusChange: ((Bool, NetworkConnectionType) -> Void)?
    var started = false

    init(isConnected: Bool = true, connectionType: NetworkConnectionType = .wifi) {
        self.isConnected = isConnected
        self.connectionType = connectionType
    }

    func start() { started = true }
    func stop() { started = false }
}

final class CoordinatorTests: XCTestCase {
    private var tempRoot: URL!
    private var prefs: InMemoryPreferencesStore!
    private var store: FileCollectionStore!
    private var player: MockAudioPlayer!
    private var clock: FakeSleepTimerClock!
    private var coordinator: CollectionCoordinator!

    override func setUp() {
        super.setUp()
        tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent("TransistorCoord-\(UUID().uuidString)", isDirectory: true)
        prefs = InMemoryPreferencesStore()
        store = FileCollectionStore(rootDirectory: tempRoot, preferences: prefs)
        player = MockAudioPlayer()
        clock = FakeSleepTimerClock()
        let radioBrowser = RadioBrowserService(preferences: prefs, mirrors: ["de1.api.radio-browser.info"])
        let probe = StreamProbeService()
        coordinator = CollectionCoordinator(
            preferences: prefs,
            store: store,
            radioBrowser: radioBrowser,
            probeService: probe,
            player: player,
            sleepTimerClock: clock,
            networkMonitor: MockNetworkMonitor(),
            startNetworkMonitor: false
        )
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempRoot)
        super.tearDown()
    }

    private func makeStation(name: String, uri: String, starred: Bool = false) -> Station {
        Station(
            starred: starred,
            name: name,
            streamUris: [uri],
            streamContent: "audio/mpeg",
            remoteStationLocation: uri,
            modificationDate: Date()
        )
    }

    func testAddDuplicateAndInvalidStation() {
        let s1 = makeStation(name: "Byte FM", uri: "http://bytefm.example.com/stream")
        XCTAssertTrue(coordinator.addStation(s1))
        XCTAssertEqual(coordinator.collection.stations.count, 1)

        // Duplicate rejected
        let duplicate = makeStation(name: "Byte FM Copy", uri: "http://bytefm.example.com/stream")
        XCTAssertFalse(coordinator.addStation(duplicate))
        XCTAssertEqual(coordinator.collection.stations.count, 1)
        XCTAssertEqual(coordinator.toastMessage, "Duplicate station.")

        // Empty / invalid rejected
        let invalid = Station(name: "", streamUris: [])
        XCTAssertFalse(coordinator.addStation(invalid))
        XCTAssertEqual(coordinator.collection.stations.count, 1)
    }

    func testEditStationStarToggleSortAndDeleteUndo() {
        let sA = makeStation(name: "Alpha Radio", uri: "http://alpha.example.com/s")
        let sB = makeStation(name: "Beta Radio", uri: "http://beta.example.com/s")
        XCTAssertTrue(coordinator.addStation(sA))
        XCTAssertTrue(coordinator.addStation(sB))
        XCTAssertEqual(coordinator.collection.stations.map { $0.name }, ["Alpha Radio", "Beta Radio"])

        // Star Beta Radio -> moves to top
        coordinator.toggleStarredStation(uuid: sB.uuid)
        XCTAssertEqual(coordinator.collection.stations.map { $0.name }, ["Beta Radio", "Alpha Radio"])
        XCTAssertTrue(coordinator.collection.stations[0].starred)

        // Edit name
        coordinator.updateStation(uuid: sA.uuid, newName: "Zeta Renamed", newStreamUri: "http://zeta.example.com/new", newStreamContent: "audio/aac")
        let updated = coordinator.collection.station(withUuid: sA.uuid)
        XCTAssertEqual(updated?.name, "Zeta Renamed")
        XCTAssertTrue(updated?.nameManuallySet ?? false)
        XCTAssertEqual(updated?.getStreamUri(), "http://zeta.example.com/new")
        XCTAssertEqual(updated?.streamContent, "audio/aac")

        // Delete and Undo
        coordinator.deleteStation(uuid: sB.uuid)
        XCTAssertEqual(coordinator.collection.stations.count, 1)
        XCTAssertNotNil(coordinator.lastDeletedStation)

        coordinator.undoLastDelete()
        XCTAssertEqual(coordinator.collection.stations.count, 2)
        XCTAssertNotNil(coordinator.collection.station(withUuid: sB.uuid))
    }

    func testPlaybackNextPreviousAndSleepTimerLifecycle() {
        let s1 = makeStation(name: "Station 1", uri: "http://s1.example.com/live")
        let s2 = makeStation(name: "Station 2", uri: "http://s2.example.com/live")
        coordinator.addStation(s1)
        coordinator.addStation(s2)

        let first = coordinator.collection.stations[0]
        let second = coordinator.collection.stations[1]

        coordinator.startPlayback(for: first)
        XCTAssertEqual(coordinator.playbackStatus, .playing)
        XCTAssertEqual(coordinator.currentlyPlayingStationUuid, first.uuid)
        XCTAssertTrue(coordinator.isPlaying)

        // Sleep timer starts and extends
        coordinator.startOrExtendSleepTimer()
        XCTAssertTrue(coordinator.sleepTimerRunning)
        XCTAssertEqual(coordinator.sleepTimerRemaining, 900, accuracy: 0.1)

        coordinator.startOrExtendSleepTimer()
        XCTAssertEqual(coordinator.sleepTimerRemaining, 1800, accuracy: 0.1)

        // Next/Previous station cycling
        coordinator.playNextStation()
        XCTAssertEqual(coordinator.currentlyPlayingStationUuid, second.uuid)
        coordinator.playPreviousStation()
        XCTAssertEqual(coordinator.currentlyPlayingStationUuid, first.uuid)

        // Expiry pauses playback
        clock.advance(by: 1900)
        XCTAssertFalse(coordinator.sleepTimerRunning)
        XCTAssertFalse(coordinator.isPlaying)
        XCTAssertEqual(player.pauseCount, 1)
    }

    func testSettingsPersistenceMutations() {
        coordinator.setThemeMode(.dark)
        coordinator.setDynamicColors(true)
        coordinator.setTapAnywherePlayback(true)
        coordinator.setLargeBufferEnabled(true)
        coordinator.setEditStationsEnabled(false)
        coordinator.setEditStreamUrisEnabled(true) // should remain disabled because editStations is false
        coordinator.setAllowLocalStreams(false)

        XCTAssertEqual(prefs.loadThemeSelection(), .dark)
        XCTAssertTrue(prefs.loadDynamicColorsEnabled())
        XCTAssertTrue(prefs.loadTapAnyWherePlayback())
        XCTAssertTrue(prefs.loadLargeBufferSize())
        XCTAssertEqual(player.bufferMultiplier, TransistorKeys.largeBufferSizeMultiplier)
        XCTAssertFalse(prefs.loadEditStationsEnabled())
        XCTAssertFalse(prefs.loadEditStreamUrisEnabled())
        XCTAssertFalse(coordinator.editStreamUrisEnabled)
        XCTAssertFalse(prefs.loadAllowLocalStreams())
        XCTAssertFalse(player.allowLocalStreams)
    }

    func testM3UExportImportAndBackupRestoreIntegration() throws {
        let s1 = makeStation(name: "First FM", uri: "http://first.example.com/s", starred: true)
        coordinator.addStation(s1)

        let exported = coordinator.exportM3UString()
        XCTAssertTrue(exported.contains("First FM"))

        let addedFromM3U = coordinator.importM3UText("#EXTM3U\n#EXTINF:-1,Second FM\nhttp://second.example.com/s\n")
        XCTAssertEqual(addedFromM3U, 1)
        XCTAssertEqual(coordinator.collection.stations.count, 2)

        // Full backup + wipe + restore
        let backupData = try coordinator.createBackupArchiveData()
        coordinator.deleteStation(uuid: coordinator.collection.stations[0].uuid)
        coordinator.deleteStation(uuid: coordinator.collection.stations[0].uuid)
        XCTAssertEqual(coordinator.collection.stations.count, 0)

        let restoredFiles = try coordinator.restoreBackupArchiveData(backupData)
        XCTAssertGreaterThanOrEqual(restoredFiles, 1)
        XCTAssertEqual(coordinator.collection.stations.count, 2)
    }

    func testDeleteAndUndoPreservesStationArtwork() {
        let station = makeStation(name: "Artwork FM", uri: "http://art.example.com/live")
        XCTAssertTrue(coordinator.addStation(station))

        let largeBytes = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x11, 0x22])
        let smallBytes = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x33, 0x44])
        _ = store.saveStationImage(stationUuid: station.uuid, imageData: largeBytes, small: false)
        _ = store.saveStationImage(stationUuid: station.uuid, imageData: smallBytes, small: true)

        coordinator.deleteStation(uuid: station.uuid)
        XCTAssertNil(store.loadStationImageData(for: station, small: false))
        XCTAssertNil(store.loadStationImageData(for: station, small: true))

        coordinator.undoLastDelete()
        let restored = coordinator.collection.station(withUuid: station.uuid)
        XCTAssertNotNil(restored)
        XCTAssertEqual(store.loadStationImageData(for: restored!, small: false), largeBytes)
        XCTAssertEqual(store.loadStationImageData(for: restored!, small: true), smallBytes)
    }

    func testRestoreBackupArchiveSyncsPreferencesAndM3U() throws {
        let s1 = makeStation(name: "Sync FM", uri: "http://sync.example.com/live", starred: true)
        XCTAssertTrue(coordinator.addStation(s1))
        let backupData = try coordinator.createBackupArchiveData()

        // Mutate preferences and delete station before restore
        coordinator.deleteStation(uuid: s1.uuid)
        prefs.saveCollectionSize(0)
        prefs.savePlayerState(PlayerState(stationPosition: -1, stationUuid: "", isPlaying: false, sleepTimerRunning: false))

        let count = try coordinator.restoreBackupArchiveData(backupData)
        XCTAssertGreaterThanOrEqual(count, 1)
        XCTAssertEqual(coordinator.collection.stations.count, 1)
        XCTAssertEqual(prefs.loadCollectionSize(), 1)
        XCTAssertEqual(prefs.loadCollectionModificationDate().timeIntervalSince1970, coordinator.collection.modificationDate.timeIntervalSince1970, accuracy: 2.0)
        XCTAssertEqual(prefs.loadPlayerState().stationPosition, 0)
        XCTAssertEqual(prefs.loadPlayerState().stationUuid, coordinator.collection.stations[0].uuid)
        XCTAssertFalse(prefs.loadPlayerState().isPlaying)

        let m3uContent = (try? String(contentsOf: store.collectionM3UURL, encoding: .utf8)) ?? ""
        XCTAssertTrue(m3uContent.contains("Sync FM"))
    }

    func testSharedRemoteStationLocationWithDistinctActiveStreamUrisAllowed() {
        let baseURI = "http://playlist.example.com/all.m3u"
        let a = Station(
            name: "Stream A",
            streamUris: ["http://a.example.com/live.mp3"],
            stream: 0,
            streamContent: "audio/mpeg",
            remoteStationLocation: baseURI
        )
        let b = Station(
            name: "Stream B",
            streamUris: ["http://b.example.com/live.aac"],
            stream: 0,
            streamContent: "audio/aac",
            remoteStationLocation: baseURI
        )
        XCTAssertTrue(coordinator.addStation(a))
        XCTAssertTrue(coordinator.addStation(b))
        XCTAssertEqual(coordinator.collection.stations.count, 2)

        // Same active stream URI remains a duplicate
        let duplicateA = Station(
            name: "Stream A Copy",
            streamUris: ["http://a.example.com/live.mp3"],
            stream: 0,
            streamContent: "audio/mpeg",
            remoteStationLocation: "http://other.example.com/x.m3u"
        )
        XCTAssertFalse(coordinator.addStation(duplicateA))
    }

    func testDeepLinkParsingAndHandlingPlayStation() async {
        let s1 = makeStation(name: "Link FM", uri: "http://link.example.com/live")
        XCTAssertTrue(coordinator.addStation(s1))
        let uuid = coordinator.collection.stations[0].uuid

        let shortcut = TransistorLaunchAction.shortcutURL(forStationUuid: uuid)
        XCTAssertEqual(shortcut.absoluteString, "transistor://play-station/\(uuid)")
        XCTAssertEqual(TransistorLaunchAction.parseURL(shortcut), .playStation(uuid: uuid))
        XCTAssertEqual(TransistorLaunchAction.parseURL(URL(string: "transistor://play-last")), .playLastStation)
        XCTAssertEqual(
            TransistorLaunchAction.parseURL(URL(string: "transistor://playlist?url=http%3A%2F%2Flist.example.com%2Fa.m3u")),
            .addPlaylistURL("http://list.example.com/a.m3u")
        )

        await coordinator.handleLaunchURL(shortcut)
        XCTAssertEqual(coordinator.currentlyPlayingStationUuid, uuid)
        XCTAssertTrue(coordinator.isPlaying)
    }

    func testExpandedStationUuidPersistence() {
        coordinator.setExpandedStationUuid("uuid-A")
        XCTAssertEqual(coordinator.expandedStationUuid, "uuid-A")
        XCTAssertEqual(prefs.loadStationListExpandedUuid(), "uuid-A")

        // Single expanded row: setting another replaces previous
        coordinator.setExpandedStationUuid("uuid-B")
        XCTAssertEqual(coordinator.expandedStationUuid, "uuid-B")
        XCTAssertEqual(prefs.loadStationListExpandedUuid(), "uuid-B")

        coordinator.setExpandedStationUuid(nil)
        XCTAssertEqual(coordinator.expandedStationUuid, "")
        XCTAssertEqual(prefs.loadStationListExpandedUuid(), "")
    }

    func testHousekeepingMigrationRunsAndCleansStaleUrisAndLegacyM3U() throws {
        // Seed legacy .m3u file into temp directory
        let legacyM3U = store.tempDirectory.appendingPathComponent("legacy-list.m3u")
        try "#EXTM3U\n#EXTINF:-1,Legacy Migrated FM\nhttp://legacy-migrated.example.com/live\n"
            .write(to: legacyM3U, atomically: true, encoding: .utf8)

        // Seed collection with a dead Android resource URI
        let staleStation = Station(
            uuid: "stale-1",
            name: "Stale FM",
            streamUris: ["http://stale.example.com/live"],
            streamContent: "audio/mpeg",
            image: "android.resource://com.y20k.transistor/drawable/ic_logo_24dp",
            smallImage: "android.resource://com.y20k.transistor/drawable/ic_logo_24dp",
            imageManuallySet: true
        )
        XCTAssertTrue(store.saveCollection(Collection(stations: [staleStation])))
        prefs.saveHouseKeepingNecessaryState(true)

        let fresh = CollectionCoordinator(
            preferences: prefs,
            store: store,
            radioBrowser: RadioBrowserService(preferences: prefs, mirrors: ["de1.api.radio-browser.info"]),
            probeService: StreamProbeService(),
            player: player,
            sleepTimerClock: clock,
            networkMonitor: MockNetworkMonitor(),
            startNetworkMonitor: false
        )

        XCTAssertFalse(prefs.isHouseKeepingNecessary())
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacyM3U.path))
        let staleAfter = fresh.collection.station(withUuid: "stale-1")
        XCTAssertEqual(staleAfter?.image, "")
        XCTAssertEqual(staleAfter?.smallImage, "")
        XCTAssertFalse(staleAfter?.imageManuallySet ?? true)
        XCTAssertEqual(fresh.collection.stations.count, 2)
    }

    func testOfflineGatingBlocksUpdateCollectionAndStationImages() async {
        let offlineMonitor = MockNetworkMonitor(isConnected: false, connectionType: .unavailable)
        let offlineCoord = CollectionCoordinator(
            preferences: prefs,
            store: store,
            radioBrowser: RadioBrowserService(preferences: prefs, mirrors: ["de1.api.radio-browser.info"]),
            probeService: StreamProbeService(),
            player: player,
            sleepTimerClock: clock,
            networkMonitor: offlineMonitor,
            startNetworkMonitor: false
        )
        XCTAssertFalse(offlineCoord.isNetworkConnected)

        let outcome = await offlineCoord.updateCollectionFromServers()
        XCTAssertEqual(outcome.updatedCount, 0)
        XCTAssertEqual(offlineCoord.toastMessage, "Connect to the Internet.")

        offlineCoord.toastMessage = nil
        await offlineCoord.updateAllStationImages()
        XCTAssertEqual(offlineCoord.toastMessage, "Connect to the Internet.")
    }

    func testDefaultAllowLocalStreamsConsistentAndFalse() {
        let suite = "com.maureranton.transistor.tests.defaults.\(UUID().uuidString)"
        let udStore = UserDefaultsPreferencesStore(suiteName: suite)
        udStore.resetAll()
        XCTAssertFalse(udStore.loadAllowLocalStreams())
        XCTAssertFalse(InMemoryPreferencesStore().loadAllowLocalStreams())
        XCTAssertFalse(AVStreamPlayer().allowLocalStreams)

        // Verify coordinator picks up false default
        let coord = CollectionCoordinator(
            preferences: udStore,
            store: store,
            radioBrowser: RadioBrowserService(preferences: udStore, mirrors: ["de1.api.radio-browser.info"]),
            probeService: StreamProbeService(),
            player: player,
            sleepTimerClock: clock,
            networkMonitor: MockNetworkMonitor(),
            startNetworkMonitor: false
        )
        XCTAssertFalse(coord.allowLocalStreamsEnabled)
    }

    func testDynamicColorsAccentDerivesFromStationArtworkColor() {
        let blueStation = Station(
            uuid: "dyn-1",
            name: "Blue FM",
            streamUris: ["http://blue.example.com/live"],
            streamContent: "audio/mpeg",
            imageColor: 0xFF2266CC
        )
        XCTAssertTrue(coordinator.addStation(blueStation))
        coordinator.setDynamicColors(false)
        let brandColor = coordinator.activeAccentARGB
        XCTAssertEqual(brandColor, 0xFFDF759B)

        coordinator.setDynamicColors(true)
        let dynamicColor = coordinator.activeAccentARGB
        XCTAssertEqual(dynamicColor, 0xFF2266CC)
        XCTAssertNotEqual(dynamicColor, brandColor)
    }

    func testMetadataHistoryFullCopyUsesInjectedClipboard() {
        var copied: String?
        coordinator.clipboardCopyHandler = { copied = $0 }
        coordinator.audioPlayerDidUpdateMetadata("Artist One - Track One")
        coordinator.audioPlayerDidUpdateMetadata("Artist Two - Track Two")
        coordinator.copyMetadataHistoryToClipboard()
        XCTAssertEqual(copied, "Artist One - Track One\nArtist Two - Track Two\n")
    }

    func testReconnectURLPreservesQueryTokenWithoutDoubleEncoding() {
        let raw = "https://stream.example.com/live?token=abc%2F123&fmt=mp3"
        let resolved = AVStreamPlayer.resolveStreamURL(from: raw)
        XCTAssertNotNil(resolved)
        XCTAssertEqual(resolved?.absoluteString, raw)
        XCTAssertFalse(resolved?.absoluteString.contains("%252F") ?? true)
    }
}
