// SPDX-License-Identifier: AGPL-3.0-only
//
//  AudioPlayerEngine.swift
//  TransistorCore
//
//  Native iOS streaming audio engine backed by AVPlayer, AVAudioSession (.playback),
//  AVPlayerItemMetadataOutput for live ICY metadata, automatic reconnect with
//  configurable buffer sizing, and Lock Screen / Control Center Now Playing controls.
//  Ported from BasePlayerService.kt / PlayerService.kt / AudioHelper.kt.
//

import Foundation
import AVFoundation
import MediaPlayer
import UIKit

public struct NowPlayingInfo: Equatable {
    public var stationName: String
    public var trackTitle: String
    public var streamingURL: String
    public var stationUuid: String
    public var artworkData: Data?

    public init(
        stationName: String = "",
        trackTitle: String = "",
        streamingURL: String = "",
        stationUuid: String = "",
        artworkData: Data? = nil
    ) {
        self.stationName = stationName
        self.trackTitle = trackTitle
        self.streamingURL = streamingURL
        self.stationUuid = stationUuid
        self.artworkData = artworkData
    }
}

public protocol AudioPlayerDelegate: AnyObject {
    func audioPlayerDidChangeStatus(_ status: PlaybackStatus)
    func audioPlayerDidUpdateMetadata(_ metadata: String)
    func audioPlayerDidFailWithError(_ message: String, retryCount: Int)
    func audioPlayerDidAdvanceToNextStation()
    func audioPlayerDidAdvanceToPreviousStation()
}

public protocol AudioPlayerProtocol: AnyObject {
    var delegate: AudioPlayerDelegate? { get set }
    var status: PlaybackStatus { get }
    var currentlyPlayingStationUuid: String? { get }
    var bufferMultiplier: Int { get set }
    var allowLocalStreams: Bool { get set }

    func play(station: Station, artworkData: Data?)
    func pause()
    func stop()
    func togglePlayPause(station: Station, artworkData: Data?)
    func updateNowPlaying(station: Station, trackTitle: String, artworkData: Data?)
}

/// AVPlayer-backed streaming radio player for iOS.
public final class AVStreamPlayer: NSObject, AudioPlayerProtocol {
    public weak var delegate: AudioPlayerDelegate?
    public private(set) var status: PlaybackStatus = .idle {
        didSet {
            if oldValue != status {
                delegate?.audioPlayerDidChangeStatus(status)
            }
        }
    }
    public private(set) var currentlyPlayingStationUuid: String?

    public var bufferMultiplier: Int = 1 {
        didSet {
            if bufferMultiplier != oldValue {
                applyBufferConfiguration()
            }
        }
    }
    public var allowLocalStreams: Bool = false

    private var player: AVPlayer?
    private var currentStation: Station?
    private var currentArtworkData: Data?
    private var statusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var failedNotificationObserver: NSObjectProtocol?
    private var metadataOutput: AVPlayerItemMetadataOutput?
    private var reconnectTimer: Timer?
    private var reconnectAttempt: Int = 0
    private let maxReconnectAttempts = TransistorKeys.defaultMaxReconnectionCount
    private let reconnectInterval = TransistorKeys.reconnectionWaitInterval
    private var commandsConfigured = false

    public override init() {
        super.init()
        configureRemoteCommands()
    }

    deinit {
        reconnectTimer?.invalidate()
        statusObservation?.invalidate()
        timeControlObservation?.invalidate()
        player?.pause()
    }

    public func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [.allowAirPlay, .allowBluetoothA2DP])
            try session.setActive(true)
        } catch {
            // Audio session activation may fail in simulator without hardware audio route; continue safely
        }
    }

    private func applyBufferConfiguration() {
        let seconds = Double(bufferMultiplier) * 2.0
        player?.currentItem?.preferredForwardBufferDuration = seconds
        player?.automaticallyWaitsToMinimizeStalling = true
    }

    public func play(station: Station, artworkData: Data? = nil) {
        let uri = station.getStreamUri()
        guard let url = AVStreamPlayer.resolveStreamURL(from: uri) else {
            status = .error
            delegate?.audioPlayerDidFailWithError("Invalid stream URL.", retryCount: reconnectAttempt)
            return
        }

        if !allowLocalStreams && StreamURLValidator.isLocalNetworkURL(uri) {
            status = .error
            delegate?.audioPlayerDidFailWithError(
                "Can't connect. Local stream? Turn on Allow Local Streams in Settings.",
                retryCount: 0
            )
            return
        }

        configureAudioSession()
        reconnectTimer?.invalidate()
        reconnectAttempt = 0

        cleanupPlayer()
        currentStation = station
        currentlyPlayingStationUuid = station.uuid
        currentArtworkData = artworkData

        let headers: [String: String] = [
            "User-Agent": TransistorKeys.userAgent,
            "Icy-MetaData": "1"
        ]
        // AVFoundation reads outbound HTTP headers from AVURLAssetHTTPHeaderFieldsKey
        let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = Double(bufferMultiplier) * 2.0

        // Attach timed metadata output to receive ICY StreamTitle updates
        let output = AVPlayerItemMetadataOutput(identifiers: nil)
        output.setDelegate(self, queue: .main)
        item.add(output)
        metadataOutput = output

        let avPlayer = AVPlayer(playerItem: item)
        avPlayer.automaticallyWaitsToMinimizeStalling = true
        self.player = avPlayer

        observePlayer(avPlayer, item: item)

        status = .buffering
        avPlayer.play()
        updateNowPlaying(station: station, trackTitle: station.name, artworkData: artworkData)
    }

    public func pause() {
        reconnectTimer?.invalidate()
        player?.pause()
        if status != .idle && status != .error {
            status = .paused
        }
    }

    public func stop() {
        reconnectTimer?.invalidate()
        reconnectAttempt = 0
        cleanupPlayer()
        currentlyPlayingStationUuid = nil
        currentStation = nil
        status = .idle
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    public func togglePlayPause(station: Station, artworkData: Data? = nil) {
        if status == .playing || status == .buffering, currentlyPlayingStationUuid == station.uuid {
            pause()
        } else {
            play(station: station, artworkData: artworkData)
        }
    }

    private func cleanupPlayer() {
        statusObservation?.invalidate()
        statusObservation = nil
        timeControlObservation?.invalidate()
        timeControlObservation = nil
        if let observer = failedNotificationObserver {
            NotificationCenter.default.removeObserver(observer)
            failedNotificationObserver = nil
        }
        if let item = player?.currentItem, let output = metadataOutput {
            item.remove(output)
        }
        metadataOutput?.setDelegate(nil, queue: nil)
        metadataOutput = nil
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
    }

    private func observePlayer(_ avPlayer: AVPlayer, item: AVPlayerItem) {
        timeControlObservation = avPlayer.observe(\.timeControlStatus, options: [.new]) { [weak self] _, change in
            guard let self = self else { return }
            switch change.newValue {
            case .some(.playing):
                self.reconnectAttempt = 0
                self.status = .playing
            case .some(.waitingToPlayAtSpecifiedRate):
                self.status = .buffering
            case .some(.paused):
                if self.status == .playing || self.status == .buffering {
                    self.status = .paused
                }
            case .none:
                break
            @unknown default:
                break
            }
        }

        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard let self = self else { return }
            switch item.status {
            case .readyToPlay:
                if self.player?.timeControlStatus == .playing {
                    self.status = .playing
                }
            case .failed:
                self.handlePlaybackError(item.error ?? NSError(domain: "Transistor", code: -1))
            case .unknown:
                break
            @unknown default:
                break
            }
        }

        if let observer = failedNotificationObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        failedNotificationObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] notification in
            self?.handlePlaybackFailedNotification(notification)
        }
    }

    private func handlePlaybackFailedNotification(_ notification: Notification) {
        let error = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
        if let station = currentStation {
            reconnectAttempt += 1
            let message = error?.localizedDescription ?? "Stream interrupted"
            delegate?.audioPlayerDidFailWithError(message, retryCount: reconnectAttempt)
            if reconnectAttempt <= maxReconnectAttempts {
                scheduleReconnect(for: station)
            } else {
                reconnectAttempt = 0
                status = .error
            }
        }
    }

    private func handlePlaybackError(_ error: Error) {
        guard let station = currentStation else {
            status = .error
            return
        }
        // Ignore benign AVFoundation "cancelled" errors triggered when replacing current item
        let nsError = error as NSError
        if nsError.code == NSURLErrorCancelled { return }

        reconnectAttempt += 1
        delegate?.audioPlayerDidFailWithError(error.localizedDescription, retryCount: reconnectAttempt)

        // Attempt reconnection up to maxReconnectAttempts every reconnectionWaitInterval (5s)
        if reconnectAttempt <= maxReconnectAttempts {
            scheduleReconnect(for: station)
        } else {
            reconnectAttempt = 0
            status = .error
        }
    }

    private func scheduleReconnect(for station: Station) {
        reconnectTimer?.invalidate()
        reconnectTimer = Timer.scheduledTimer(withTimeInterval: reconnectInterval, repeats: false) { [weak self] _ in
            guard let self = self, self.currentlyPlayingStationUuid == station.uuid else { return }
            self.status = .buffering
            self.reconnectActiveItem(station: station)
        }
    }

    /// Resolves a stream URL string directly when valid, only percent-encoding as a fallback,
    /// preventing double-encoding of query/token parameters during reconnect.
    public static func resolveStreamURL(from raw: String) -> URL? {
        if let direct = URL(string: raw) {
            return direct
        }
        if let encoded = raw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let url = URL(string: encoded) {
            return url
        }
        return nil
    }

    private func reconnectActiveItem(station: Station) {
        guard let url = AVStreamPlayer.resolveStreamURL(from: station.getStreamUri()) else { return }
        let headers: [String: String] = [
            "User-Agent": TransistorKeys.userAgent,
            "Icy-MetaData": "1"
        ]
        // AVFoundation reads outbound HTTP headers from AVURLAssetHTTPHeaderFieldsKey
        let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = Double(bufferMultiplier) * 2.0
        let output = AVPlayerItemMetadataOutput(identifiers: nil)
        output.setDelegate(self, queue: .main)
        item.add(output)
        metadataOutput = output
        guard let avPlayer = player else { return }
        avPlayer.replaceCurrentItem(with: item)
        observePlayer(avPlayer, item: item)
        avPlayer.play()
    }

    public func updateNowPlaying(station: Station, trackTitle: String, artworkData: Data?) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: trackTitle.isEmpty ? station.name : trackTitle,
            MPMediaItemPropertyArtist: station.name,
            MPMediaItemPropertyAlbumTitle: station.name,
            MPMediaItemPropertyMediaType: MPMediaType.anyAudio.rawValue,
            MPNowPlayingInfoPropertyIsLiveStream: true
        ]
        if let data = artworkData, let image = UIImage(data: data) {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = (status == .playing) ? .playing : .paused
    }

    private func configureRemoteCommands() {
        guard !commandsConfigured else { return }
        commandsConfigured = true
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.addTarget { [weak self] _ in
            guard let self = self, let station = self.currentStation else { return .noActionableNowPlayingItem }
            self.play(station: station, artworkData: self.currentArtworkData)
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            self?.pause()
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            guard let self = self, let station = self.currentStation else { return .noActionableNowPlayingItem }
            self.togglePlayPause(station: station, artworkData: self.currentArtworkData)
            return .success
        }
        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            self?.delegate?.audioPlayerDidAdvanceToNextStation()
            return .success
        }
        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            self?.delegate?.audioPlayerDidAdvanceToPreviousStation()
            return .success
        }
        center.stopCommand.isEnabled = true
        center.stopCommand.addTarget { [weak self] _ in
            self?.stop()
            return .success
        }
    }
}

extension AVStreamPlayer: AVPlayerItemMetadataOutputPushDelegate {
    public func metadataOutput(
        _ output: AVPlayerItemMetadataOutput,
        didOutputTimedMetadataGroups groups: [AVTimedMetadataGroup],
        from track: AVPlayerItemTrack?
    ) {
        for group in groups {
            for item in group.items {
                if let value = item.stringValue {
                    let parsed = ICYMetadataParser.parseStreamTitle(from: value)
                        ?? ICYMetadataParser.sanitizeMetadata(value)
                    if !parsed.isEmpty {
                        delegate?.audioPlayerDidUpdateMetadata(parsed)
                    }
                } else if let extra = item.extraAttributes {
                    let parsed = ICYMetadataParser.parseTimedMetadataUserInfo(extra)
                    for title in parsed {
                        delegate?.audioPlayerDidUpdateMetadata(title)
                    }
                }
            }
        }
    }
}
