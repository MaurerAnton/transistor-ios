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
            sleepTimerClock: clock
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
}
