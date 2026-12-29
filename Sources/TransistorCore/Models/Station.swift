// SPDX-License-Identifier: AGPL-3.0-only
//
//  Station.swift
//  TransistorCore
//
//  Port of org.y20k.transistor.core.Station with full Codable persistence
//  compatibility with Transistor's collection.json format.
//

import Foundation

public struct Station: Codable, Equatable, Hashable, Identifiable {
    public var uuid: String
    public var starred: Bool
    public var name: String
    public var nameManuallySet: Bool
    public var streamUris: [String]
    public var stream: Int
    public var streamContent: String
    public var homepage: String
    public var image: String
    public var smallImage: String
    public var imageColor: Int
    public var imageManuallySet: Bool
    public var remoteImageLocation: String
    public var remoteStationLocation: String
    public var modificationDate: Date
    public var isPlaying: Bool
    public var radioBrowserStationUuid: String
    public var codec: String
    public var bitrate: Int
    public var radioBrowserChangeUuid: String

    public var id: String { uuid }

    private enum CodingKeys: String, CodingKey {
        case uuid
        case starred
        case name
        case nameManuallySet
        case streamUris
        case stream
        case streamContent
        case homepage
        case image
        case smallImage
        case imageColor
        case imageManuallySet
        case remoteImageLocation
        case remoteStationLocation
        case modificationDate
        case isPlaying
        case radioBrowserStationUuid
        case codec
        case bitrate
        case radioBrowserChangeUuid
    }

    public init(
        uuid: String = UUID().uuidString,
        starred: Bool = false,
        name: String = "",
        nameManuallySet: Bool = false,
        streamUris: [String] = [],
        stream: Int = 0,
        streamContent: String = TransistorKeys.mimeTypeUnsupported,
        homepage: String = "",
        image: String = "",
        smallImage: String = "",
        imageColor: Int = -1,
        imageManuallySet: Bool = false,
        remoteImageLocation: String = "",
        remoteStationLocation: String = "",
        modificationDate: Date = TransistorKeys.defaultDate,
        isPlaying: Bool = false,
        radioBrowserStationUuid: String = "",
        codec: String = "",
        bitrate: Int = 0,
        radioBrowserChangeUuid: String = ""
    ) {
        self.uuid = uuid
        self.starred = starred
        self.name = name
        self.nameManuallySet = nameManuallySet
        self.streamUris = streamUris
        self.stream = stream
        self.streamContent = streamContent
        self.homepage = homepage
        self.image = image
        self.smallImage = smallImage
        self.imageColor = imageColor
        self.imageManuallySet = imageManuallySet
        self.remoteImageLocation = remoteImageLocation
        self.remoteStationLocation = remoteStationLocation
        self.modificationDate = modificationDate
        self.isPlaying = isPlaying
        self.radioBrowserStationUuid = radioBrowserStationUuid
        self.codec = codec
        self.bitrate = bitrate
        self.radioBrowserChangeUuid = radioBrowserChangeUuid
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.uuid = try c.decodeIfPresent(String.self, forKey: .uuid) ?? UUID().uuidString
        self.starred = try c.decodeIfPresent(Bool.self, forKey: .starred) ?? false
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.nameManuallySet = try c.decodeIfPresent(Bool.self, forKey: .nameManuallySet) ?? false
        self.streamUris = try c.decodeIfPresent([String].self, forKey: .streamUris) ?? []
        self.stream = try c.decodeIfPresent(Int.self, forKey: .stream) ?? 0
        self.streamContent = try c.decodeIfPresent(String.self, forKey: .streamContent) ?? TransistorKeys.mimeTypeUnsupported
        self.homepage = try c.decodeIfPresent(String.self, forKey: .homepage) ?? ""
        self.image = try c.decodeIfPresent(String.self, forKey: .image) ?? ""
        self.smallImage = try c.decodeIfPresent(String.self, forKey: .smallImage) ?? ""
        self.imageColor = try c.decodeIfPresent(Int.self, forKey: .imageColor) ?? -1
        self.imageManuallySet = try c.decodeIfPresent(Bool.self, forKey: .imageManuallySet) ?? false
        self.remoteImageLocation = try c.decodeIfPresent(String.self, forKey: .remoteImageLocation) ?? ""
        self.remoteStationLocation = try c.decodeIfPresent(String.self, forKey: .remoteStationLocation) ?? ""
        if let date = try c.decodeIfPresent(Date.self, forKey: .modificationDate) {
            self.modificationDate = date
        } else if let str = try c.decodeIfPresent(String.self, forKey: .modificationDate) {
            self.modificationDate = DateTimeHelper.convertFromRfc2822(str)
        } else if let secs = try c.decodeIfPresent(Double.self, forKey: .modificationDate) {
            self.modificationDate = Date(timeIntervalSince1970: secs)
        } else {
            self.modificationDate = TransistorKeys.defaultDate
        }
        self.isPlaying = try c.decodeIfPresent(Bool.self, forKey: .isPlaying) ?? false
        self.radioBrowserStationUuid = try c.decodeIfPresent(String.self, forKey: .radioBrowserStationUuid) ?? ""
        self.codec = try c.decodeIfPresent(String.self, forKey: .codec) ?? ""
        self.bitrate = try c.decodeIfPresent(Int.self, forKey: .bitrate) ?? 0
        self.radioBrowserChangeUuid = try c.decodeIfPresent(String.self, forKey: .radioBrowserChangeUuid) ?? ""
    }

    /// Returns the currently active stream URI or empty string if unavailable.
    public func getStreamUri() -> String {
        guard !streamUris.isEmpty else { return "" }
        let idx = (stream >= 0 && stream < streamUris.count) ? stream : 0
        return streamUris[idx]
    }

    /// Checks whether the station satisfies all minimum required properties (matches Station.isValid).
    public var isValid: Bool {
        let uri = getStreamUri()
        return !uuid.isEmpty &&
            !name.isEmpty &&
            !streamUris.isEmpty &&
            !uri.isEmpty &&
            modificationDate != TransistorKeys.defaultDate &&
            streamContent != TransistorKeys.mimeTypeUnsupported
    }

    /// Normalized MIME category label for AVAudioSession / media metadata.
    public var mediaType: String {
        let lowered = streamContent.lowercased()
        if TransistorKeys.mimeTypesMPEG.contains(lowered) { return "audio/mpeg" }
        if TransistorKeys.mimeTypesAAC.contains(lowered) { return "audio/aac" }
        if TransistorKeys.mimeTypesHLS.contains(lowered) { return "application/x-mpegURL" }
        if TransistorKeys.mimeTypesOGG.contains(lowered) { return "audio/ogg" }
        return TransistorKeys.mimeTypeUnsupported
    }

    public func deepCopy() -> Station {
        Station(
            uuid: uuid,
            starred: starred,
            name: name,
            nameManuallySet: nameManuallySet,
            streamUris: streamUris,
            stream: stream,
            streamContent: streamContent,
            homepage: homepage,
            image: image,
            smallImage: smallImage,
            imageColor: imageColor,
            imageManuallySet: imageManuallySet,
            remoteImageLocation: remoteImageLocation,
            remoteStationLocation: remoteStationLocation,
            modificationDate: modificationDate,
            isPlaying: isPlaying,
            radioBrowserStationUuid: radioBrowserStationUuid,
            codec: codec,
            bitrate: bitrate,
            radioBrowserChangeUuid: radioBrowserChangeUuid
        )
    }

    public var displaySubtitle: String {
        if !codec.isEmpty && bitrate > 0 {
            return "\(codec) - \(bitrate) kbps"
        } else if !codec.isEmpty {
            return codec
        } else {
            return getStreamUri()
        }
    }
}
