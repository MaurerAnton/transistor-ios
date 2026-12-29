// SPDX-License-Identifier: AGPL-3.0-only
//
//  TransistorKeys.swift
//  TransistorCore
//
//  Central application constants ported from Keys.kt of y20k/transistor.
//

import Foundation

public enum TransistorKeys {
    public static let applicationName = "Transistor"
    public static let appVersionName = "\"The Width of a Circle\""
    public static let versionName = "1.0.0"

    // Collection format version
    public static let currentCollectionClassVersionNumber = 0

    // Time intervals (seconds)
    public static let updateRepeatInterval: TimeInterval = 4 * 60 * 60
    public static let minimumTimeBetweenUpdates: TimeInterval = 180.0
    public static let sleepTimerDuration: TimeInterval = 15 * 60
    public static let sleepTimerInterval: TimeInterval = 1.0
    public static let reconnectionWaitInterval: TimeInterval = 5.0
    public static let defaultTransitionAnimationDuration: TimeInterval = 0.1
    public static let searchDebounceInterval: TimeInterval = 1.0

    // Metadata history
    public static let defaultSizeOfMetadataHistory = 25
    public static let defaultMaxLengthOfMetadataEntry = 127

    // Playback & reconnection
    public static let defaultMaxReconnectionCount = 20
    public static let maxPlaybackRestartAttempts = 5
    public static let largeBufferSizeMultiplier = 8

    // Images
    public static let sizeStationImageSmall = 360
    public static let sizeStationImage = 960
    public static let imageJpegCompressionQuality: CGFloat = 0.75

    // Folders & files
    public static let folderCollection = "collection"
    public static let folderImages = "images"
    public static let folderTemp = "temp"
    public static let collectionFile = "collection.json"
    public static let collectionM3UFile = "collection.m3u"
    public static let collectionBackupFile = "transistor-backup.zip"
    public static let stationImageFile = "station-image.jpg"
    public static let stationSmallImageFile = "station-image-small.jpg"
    public static let playlistExtensions = [".m3u", ".pls", ".m3u8"]

    // MIME types
    public static let charsetUndefined = "undefined"
    public static let mimeTypeJpg = "image/jpeg"
    public static let mimeTypePng = "image/png"
    public static let mimeTypeMpeg = "audio/mpeg"
    public static let mimeTypeHls = "application/vnd.apple.mpegurl.audio"
    public static let mimeTypeM3U = "audio/x-mpegurl"
    public static let mimeTypePls = "audio/x-scpls"
    public static let mimeTypeXml = "text/xml"
    public static let mimeTypeZip = "application/zip"
    public static let mimeTypeOctetStream = "application/octet-stream"
    public static let mimeTypeUnsupported = "unsupported"

    public static let mimeTypesM3U: Set<String> = [
        "application/mpegurl",
        "application/x-mpegurl",
        "audio/mpegurl",
        "audio/x-mpegurl"
    ]
    public static let mimeTypesPLS: Set<String> = [
        "audio/x-scpls",
        "application/pls+xml"
    ]
    public static let mimeTypesHLS: Set<String> = [
        "application/vnd.apple.mpegurl",
        "application/vnd.apple.mpegurl.audio"
    ]
    public static let mimeTypesMPEG: Set<String> = ["audio/mpeg"]
    public static let mimeTypesOGG: Set<String> = ["audio/ogg", "application/ogg", "audio/opus"]
    public static let mimeTypesAAC: Set<String> = ["audio/aac", "audio/aacp"]
    public static let mimeTypesImage: Set<String> = ["image/png", "image/jpeg"]
    public static let mimeTypesFavicon: Set<String> = ["image/x-icon", "image/vnd.microsoft.icon"]
    public static let mimeTypesZip: Set<String> = [
        "application/zip",
        "application/x-zip-compressed",
        "multipart/x-zip"
    ]
    public static let mimeTypesAudioStream: Set<String> =
        mimeTypesMPEG.union(mimeTypesOGG).union(mimeTypesAAC).union(mimeTypesHLS)

    // Radio-Browser API
    public static let radioBrowserApiBase = "all.api.radio-browser.info"
    public static let radioBrowserApiDefault = "de1.api.radio-browser.info"
    public static let radioBrowserApiMirrors: [String] = [
        "de1.api.radio-browser.info",
        "de2.api.radio-browser.info",
        "nl1.api.radio-browser.info",
        "at1.api.radio-browser.info",
        "fi1.api.radio-browser.info"
    ]
    public static let userAgent = "Transistor/\(versionName)"

    // Theme identifiers (matching upsteam Keys.kt values)
    public static let stateThemeFollowSystem = "stateFollowSystem"
    public static let stateThemeLightMode = "stateLightMode"
    public static let stateThemeDarkMode = "stateDarkMode"

    // Default URLs
    public static let reportIssueURL = URL(string: "https://codeberg.org/y20k/transistor/issues")!
    public static let upstreamRepositoryURL = URL(string: "https://codeberg.org/y20k/transistor")!
    public static let radioBrowserURL = URL(string: "https://www.radio-browser.info")!

    public static let defaultDate = Date(timeIntervalSince1970: 0)
    public static let defaultRFC2822Date = "Thu, 01 Jan 1970 01:00:00 +0100"

    public static func isPlaylistMimeType(_ mime: String) -> Bool {
        let lowered = mime.lowercased()
        return mimeTypesM3U.contains(lowered) || mimeTypesPLS.contains(lowered)
    }

    public static func isSupportedStreamMimeType(_ mime: String) -> Bool {
        let lowered = mime.lowercased()
        return mimeTypesAudioStream.contains(lowered)
    }
}
