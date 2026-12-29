// SPDX-License-Identifier: AGPL-3.0-only
//
//  CollectionStore.swift
//  TransistorCore
//
//  JSON collection persistence compatible with Transistor's collection.json
//  format, M3U export/import, and image storage ported from FileHelper.kt,
//  CollectionHelper.kt, and ImportHelper.kt.
//

import Foundation

public protocol CollectionStorageProtocol: AnyObject {
    var rootDirectory: URL { get }
    var collectionDirectory: URL { get }
    var imagesDirectory: URL { get }
    var tempDirectory: URL { get }
    var collectionFileURL: URL { get }
    var collectionM3UURL: URL { get }

    func loadCollection() -> Collection
    func saveCollection(_ collection: Collection, lastSave date: Date) -> Bool
    func savePlaybackState(collection: Collection, stationUuid: String, isPlaying: Bool) -> Collection
    func backupCollectionAsM3U(_ collection: Collection)
    func deleteStationImages(for uuids: [String])
    func stationImageURL(for station: Station, small: Bool) -> URL?
    func saveStationImage(stationUuid: String, imageData: Data, small: Bool) -> String?
    func loadStationImageData(for station: Station, small: Bool) -> Data?
    func clearTempDirectory()
}

public final class FileCollectionStore: CollectionStorageProtocol {
    public let rootDirectory: URL
    public let collectionDirectory: URL
    public let imagesDirectory: URL
    public let tempDirectory: URL
    public let collectionFileURL: URL
    public let collectionM3UURL: URL

    private let preferences: PreferencesStoring
    private let fileManager: FileManager

    public init(rootDirectory: URL, preferences: PreferencesStoring, fileManager: FileManager = .default) {
        self.rootDirectory = rootDirectory
        self.collectionDirectory = rootDirectory.appendingPathComponent(TransistorKeys.folderCollection, isDirectory: true)
        self.imagesDirectory = rootDirectory.appendingPathComponent(TransistorKeys.folderImages, isDirectory: true)
        self.tempDirectory = rootDirectory.appendingPathComponent(TransistorKeys.folderTemp, isDirectory: true)
        self.collectionFileURL = self.collectionDirectory.appendingPathComponent(TransistorKeys.collectionFile)
        self.collectionM3UURL = self.collectionDirectory.appendingPathComponent(TransistorKeys.collectionM3UFile)
        self.preferences = preferences
        self.fileManager = fileManager

        try? fileManager.createDirectory(at: collectionDirectory, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    public static func defaultRootDirectory() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return docs.appendingPathComponent("TransistorData", isDirectory: true)
    }

    /// Custom JSON encoder/decoder using upstream Android Gson date format ("M/d/yy h:mm a")
    /// while continuing to decode Gson, RFC 2822, ISO 8601, and epoch timestamps on read.
    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(DateTimeHelper.convertToGsonFormat(date))
        }
        return encoder
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            if let str = try? container.decode(String.self) {
                if let gson = DateTimeHelper.convertFromGsonFormat(str) {
                    return gson
                }
                if let iso = ISO8601DateFormatter().date(from: str) {
                    return iso
                }
                let rfc = DateTimeHelper.convertFromRfc2822(str)
                if rfc != TransistorKeys.defaultDate {
                    return rfc
                }
                return rfc
            }
            if let secs = try? container.decode(Double.self) {
                return Date(timeIntervalSince1970: secs)
            }
            return TransistorKeys.defaultDate
        }
        return decoder
    }

    public func encodeCollectionJSON(_ collection: Collection) throws -> Data {
        try Self.makeEncoder().encode(collection)
    }

    public func decodeCollectionJSON(_ data: Data) throws -> Collection {
        try Self.makeDecoder().decode(Collection.self, from: data)
    }

    public func loadCollection() -> Collection {
        guard fileManager.fileExists(atPath: collectionFileURL.path),
              let data = try? Data(contentsOf: collectionFileURL),
              !data.isEmpty,
              let collection = try? decodeCollectionJSON(data) else {
            return Collection(modificationDate: TransistorKeys.defaultDate)
        }
        return collection
    }

    @discardableResult
    public func saveCollection(_ collection: Collection, lastSave date: Date = Date()) -> Bool {
        let newSize = collection.stations.count
        let previousSize = preferences.loadCollectionSize()

        // Do not override an existing collection with an empty one - except when last station is deleted (matches FileHelper.saveCollection)
        guard newSize > 0 || previousSize == 1 || previousSize == -1 else {
            return false
        }

        var copy = collection
        copy.modificationDate = date
        copy.version = TransistorKeys.currentCollectionClassVersionNumber

        guard let data = try? encodeCollectionJSON(copy), !data.isEmpty else {
            return false
        }

        do {
            try fileManager.createDirectory(at: collectionDirectory, withIntermediateDirectories: true)
            try data.write(to: collectionFileURL, options: .atomic)
            preferences.saveCollectionModificationDate(date)
            preferences.saveCollectionSize(newSize)
            backupCollectionAsM3U(copy)
            return true
        } catch {
            return false
        }
    }

    public func savePlaybackState(collection: Collection, stationUuid: String, isPlaying: Bool) -> Collection {
        var updated = collection
        for i in updated.stations.indices {
            updated.stations[i].isPlaying = (updated.stations[i].uuid == stationUuid) ? isPlaying : false
        }
        let now = Date()
        updated.modificationDate = now
        _ = saveCollection(updated, lastSave: now)
        return updated
    }

    public func backupCollectionAsM3U(_ collection: Collection) {
        let m3u = M3UParser.exportM3U(collection: collection)
        try? fileManager.createDirectory(at: collectionDirectory, withIntermediateDirectories: true)
        try? m3u.data(using: .utf8)?.write(to: collectionM3UURL, options: .atomic)
    }

    public func deleteStationImages(for uuids: [String]) {
        for uuid in uuids {
            let dir = imagesDirectory.appendingPathComponent(uuid, isDirectory: true)
            try? fileManager.removeItem(at: dir)
        }
    }

    public func stationImageURL(for station: Station, small: Bool) -> URL? {
        let fileName = small ? TransistorKeys.stationSmallImageFile : TransistorKeys.stationImageFile
        let url = imagesDirectory
            .appendingPathComponent(station.uuid, isDirectory: true)
            .appendingPathComponent(fileName)
        return fileManager.fileExists(atPath: url.path) ? url : nil
    }

    public func saveStationImage(stationUuid: String, imageData: Data, small: Bool) -> String? {
        let fileName = small ? TransistorKeys.stationSmallImageFile : TransistorKeys.stationImageFile
        let dir = imagesDirectory.appendingPathComponent(stationUuid, isDirectory: true)
        let target = dir.appendingPathComponent(fileName)
        do {
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            try imageData.write(to: target, options: .atomic)
            return target.absoluteString
        } catch {
            return nil
        }
    }

    public func loadStationImageData(for station: Station, small: Bool) -> Data? {
        if let url = stationImageURL(for: station, small: small),
           let data = try? Data(contentsOf: url) {
            return data
        }
        let pathStr = small ? station.smallImage : station.image
        if !pathStr.isEmpty, let url = URL(string: pathStr), url.isFileURL,
           let data = try? Data(contentsOf: url) {
            return data
        }
        if !pathStr.isEmpty && fileManager.fileExists(atPath: pathStr),
           let data = try? Data(contentsOf: URL(fileURLWithPath: pathStr)) {
            return data
        }
        return nil
    }

    public func clearTempDirectory() {
        try? fileManager.removeItem(at: tempDirectory)
        try? fileManager.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }
}

/// Computes the default favicon URL for a station address (matches CollectionHelper.getFaviconAddress).
public enum FaviconURLResolver {
    public static func faviconAddress(for urlString: String) -> String {
        guard let url = URL(string: urlString), var host = url.host, !host.isEmpty else {
            return ""
        }
        if !host.lowercased().hasPrefix("www.") {
            let parts = host.split(separator: ".")
            if parts.count == 2 {
                host = "www.\(host)"
            } else if parts.count >= 3 {
                host = "www.\(parts.suffix(2).joined(separator: "."))"
            }
        }
        return "http://\(host)/favicon.ico"
    }
}
