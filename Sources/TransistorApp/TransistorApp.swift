// SPDX-License-Identifier: AGPL-3.0-only
//
//  TransistorApp.swift
//  Transistor
//
//  Native SwiftUI application entry point for Transistor iOS.
//

import SwiftUI
import TransistorCore

@main
struct TransistorApp: App {
    @StateObject private var coordinator: CollectionCoordinator

    init() {
        let args = ProcessInfo.processInfo.arguments
        let isUITest = args.contains("--uitest") || args.contains("-UITest")

        let prefs: PreferencesStoring
        let storageRoot: URL

        if args.contains("--reset-state") {
            let suite = "com.maureranton.transistor.uitests"
            let store = UserDefaultsPreferencesStore(suiteName: suite)
            store.resetAll()
            prefs = store
            storageRoot = FileManager.default.temporaryDirectory.appendingPathComponent("TransistorUITest-\(UUID().uuidString)", isDirectory: true)
        } else {
            let store = UserDefaultsPreferencesStore()
            prefs = store
            storageRoot = FileCollectionStore.defaultRootDirectory()
        }

        // Default to seeded sample stations in UI test mode only when explicitly requested
        let collectionStore = FileCollectionStore(rootDirectory: storageRoot, preferences: prefs)
        if args.contains("--seed-sample") && collectionStore.loadCollection().stations.isEmpty {
            let cal = Calendar(identifier: .gregorian)
            let sampleDate = cal.date(from: DateComponents(year: 2025, month: 1, day: 1)) ?? Date()
            let sample1 = Station(
                uuid: "11111111-1111-1111-1111-111111111111",
                starred: true,
                name: "Byte FM",
                nameManuallySet: false,
                streamUris: ["http://bytefm.cast.addradio.de/bytefm/main/mid/stream"],
                stream: 0,
                streamContent: TransistorKeys.mimeTypeMpeg,
                modificationDate: sampleDate,
                codec: "MP3",
                bitrate: 128
            )
            let sample2 = Station(
                uuid: "22222222-2222-2222-2222-222222222222",
                starred: false,
                name: "Radio Paradise",
                nameManuallySet: false,
                streamUris: ["http://stream.radioparadise.com/aac-128"],
                stream: 0,
                streamContent: "audio/aac",
                modificationDate: sampleDate,
                codec: "AAC",
                bitrate: 128
            )
            let seeded = Collection(stations: [sample1, sample2], modificationDate: sampleDate).sorted()
            collectionStore.saveCollection(seeded, lastSave: sampleDate)
            prefs.saveCollectionSize(2)
        }

        let radioBrowser = RadioBrowserService(preferences: prefs)
        let probeService = StreamProbeService()
        let imageService = StationImageService()
        // In UI tests, avoid network audio streaming side effects unless needed
        let player: AudioPlayerProtocol = isUITest ? SilentSimulatedPlayer() : AVStreamPlayer()

        let coord = CollectionCoordinator(
            preferences: prefs,
            store: collectionStore,
            radioBrowser: radioBrowser,
            probeService: probeService,
            imageService: imageService,
            player: player
        )
        (prefs as? UserDefaultsPreferencesStore)?.startTrackingState()
        _coordinator = StateObject(wrappedValue: coord)
    }

    var body: some Scene {
        WindowGroup {
            StationListView()
                .environmentObject(coordinator)
                .preferredColorScheme(coordinator.themeMode.colorScheme)
                .tint(coordinator.dynamicColorsEnabled
                    ? Color(argb: coordinator.activeAccentARGB, fallback: TransistorPalette.brandAccent)
                    : TransistorPalette.brandAccent)
                .onOpenURL { url in
                    Task {
                        await coordinator.handleLaunchURL(url)
                    }
                }
        }
    }
}

/// Lightweight simulated player used during UI testing so playback state transitions and sleep timer
/// can be verified deterministically without depending on external network audio streams.
final class SilentSimulatedPlayer: AudioPlayerProtocol {
    weak var delegate: AudioPlayerDelegate?
    private(set) var status: PlaybackStatus = .idle
    private(set) var currentlyPlayingStationUuid: String?
    var bufferMultiplier: Int = 1
    var allowLocalStreams: Bool = true

    func play(station: Station, artworkData: Data?) {
        currentlyPlayingStationUuid = station.uuid
        status = .playing
        delegate?.audioPlayerDidChangeStatus(.playing)
    }

    func pause() {
        status = .paused
        delegate?.audioPlayerDidChangeStatus(.paused)
    }

    func stop() {
        status = .idle
        currentlyPlayingStationUuid = nil
        delegate?.audioPlayerDidChangeStatus(.idle)
    }

    func togglePlayPause(station: Station, artworkData: Data?) {
        if status == .playing || status == .buffering {
            pause()
        } else {
            play(station: station, artworkData: artworkData)
        }
    }

    func updateNowPlaying(station: Station, trackTitle: String, artworkData: Data?) {}
}
