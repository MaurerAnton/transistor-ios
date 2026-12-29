// SPDX-License-Identifier: AGPL-3.0-only
//
//  CollectionAndBackupTests.swift
//  TransistorTests
//
//  Tests for collection.json persistence, legacy date migration, sorting,
//  collection file backups, and ZIP backup/restore with zip-slip defense.
//

import XCTest
import Compression
@testable import TransistorCore

final class CollectionAndBackupTests: XCTestCase {
    private var tempRoot: URL!
    private var prefs: InMemoryPreferencesStore!
    private var store: FileCollectionStore!

    override func setUp() {
        super.setUp()
        tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent("TransistorTests-\(UUID().uuidString)", isDirectory: true)
        prefs = InMemoryPreferencesStore()
        store = FileCollectionStore(rootDirectory: tempRoot, preferences: prefs)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempRoot)
        super.tearDown()
    }

    func testCollectionJSONRoundTrip() {
        let now = Date(timeIntervalSince1970: 1710000000)
        let s1 = Station(uuid: "u1", starred: true, name: "Byte FM", nameManuallySet: true, streamUris: ["http://byte.example.com/s"], stream: 0, streamContent: "audio/mpeg", homepage: "https://byte.fm", image: "/tmp/a.jpg", smallImage: "/tmp/as.jpg", imageColor: 0xFF112233, imageManuallySet: true, remoteImageLocation: "http://byte.example.com/favicon.ico", remoteStationLocation: "http://byte.example.com/s", modificationDate: now, isPlaying: true, radioBrowserStationUuid: "rb-1", codec: "MP3", bitrate: 128, radioBrowserChangeUuid: "chg-1")
        let s2 = Station(uuid: "u2", starred: false, name: "Alpha Radio", streamUris: ["http://alpha.example.com/s"], streamContent: "audio/aac", modificationDate: now)
        let collection = Collection(stations: [s1, s2], modificationDate: now)

        XCTAssertTrue(store.saveCollection(collection, lastSave: now))
        let loaded = store.loadCollection()

        XCTAssertEqual(loaded.version, TransistorKeys.currentCollectionClassVersionNumber)
        XCTAssertEqual(loaded.stations.count, 2)
        XCTAssertEqual(loaded.stations[0].name, "Byte FM")
        XCTAssertEqual(loaded.stations[0].starred, true)
        XCTAssertEqual(loaded.stations[0].imageColor, 0xFF112233)
        XCTAssertEqual(loaded.stations[0].radioBrowserStationUuid, "rb-1")
        XCTAssertEqual(loaded.stations[0].codec, "MP3")
        XCTAssertEqual(loaded.stations[0].bitrate, 128)
        XCTAssertEqual(loaded.stations[1].streamContent, "audio/aac")
        XCTAssertEqual(prefs.loadCollectionSize(), 2)
        XCTAssertEqual(loaded.modificationDate.timeIntervalSince1970, now.timeIntervalSince1970, accuracy: 1.0)

        // Verify collection.m3u backup file was written alongside collection.json
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.collectionM3UURL.path))
        let m3u = (try? String(contentsOf: store.collectionM3UURL, encoding: .utf8)) ?? ""
        XCTAssertTrue(m3u.contains("Byte FM"))
    }

    func testLegacyTransistorGsonJSONDecoding() throws {
        let legacyJSON = """
        {
          "modificationDate": "3/15/24 4:30 PM",
          "stations": [
            {
              "codec": "MP3",
              "bitrate": 192,
              "homepage": "https://example.org",
              "image": "",
              "imageColor": -1,
              "isPlaying": false,
              "modificationDate": "3/15/24 4:30 PM",
              "name": "Legacy Station",
              "streamContent": "audio/mpeg",
              "streamUris": ["http://legacy.example.org/live"],
              "starred": true,
              "uuid": "legacy-uuid-123"
            }
          ],
          "version": 0
        }
        """
        let data = Data(legacyJSON.utf8)
        let decoded = try store.decodeCollectionJSON(data)
        XCTAssertEqual(decoded.version, 0)
        XCTAssertEqual(decoded.stations.count, 1)
        XCTAssertEqual(decoded.stations[0].uuid, "legacy-uuid-123")
        XCTAssertEqual(decoded.stations[0].name, "Legacy Station")
        XCTAssertTrue(decoded.stations[0].starred)
        XCTAssertEqual(decoded.stations[0].getStreamUri(), "http://legacy.example.org/live")
        XCTAssertEqual(decoded.stations[0].bitrate, 192)
        XCTAssertNotEqual(decoded.stations[0].modificationDate, TransistorKeys.defaultDate)
    }

    func testSaveEmptyCollectionDoesNotOverwriteExistingNonEmptyCollection() {
        let now = Date()
        let s1 = Station(name: "Station A", streamUris: ["http://a.example.com/s"], streamContent: "audio/mpeg", modificationDate: now)
        let s2 = Station(name: "Station B", streamUris: ["http://b.example.com/s"], streamContent: "audio/mpeg", modificationDate: now)
        XCTAssertTrue(store.saveCollection(Collection(stations: [s1, s2], modificationDate: now)))
        XCTAssertEqual(prefs.loadCollectionSize(), 2)

        // Attempt to overwrite with empty collection when previous size was 2 -> rejected
        let savedEmpty = store.saveCollection(Collection(stations: [], modificationDate: now))
        XCTAssertFalse(savedEmpty)
        XCTAssertEqual(store.loadCollection().stations.count, 2)

        // When previous size == 1 (last station deleted), empty collection save IS allowed
        XCTAssertTrue(store.saveCollection(Collection(stations: [s1], modificationDate: now)))
        XCTAssertEqual(prefs.loadCollectionSize(), 1)
        let allowedEmpty = store.saveCollection(Collection(stations: [], modificationDate: now))
        XCTAssertTrue(allowedEmpty)
        XCTAssertEqual(store.loadCollection().stations.count, 0)
    }

    func testCollectionSortingStarredFirstThenCaseInsensitiveName() {
        let now = Date()
        let b = Station(name: "beta FM", streamUris: ["http://b"], modificationDate: now)
        let a = Station(name: "Alpha FM", streamUris: ["http://a"], modificationDate: now)
        let zStarred = Station(starred: true, name: "zulu Starred", streamUris: ["http://z"], modificationDate: now)
        let aStarred = Station(starred: true, name: "alpha Starred", streamUris: ["http://as"], modificationDate: now)

        let sorted = Collection(stations: [b, a, zStarred, aStarred]).sorted()
        XCTAssertEqual(sorted.stations.map { $0.name }, ["alpha Starred", "zulu Starred", "Alpha FM", "beta FM"])
    }

    func testStationValidityAndDeepCopy() {
        let now = Date()
        var s = Station(name: "Valid FM", streamUris: ["http://valid.example.com/s"], streamContent: "audio/mpeg", modificationDate: now)
        XCTAssertTrue(s.isValid)

        var copy = s.deepCopy()
        copy.name = "Modified Copy"
        XCTAssertEqual(s.name, "Valid FM")
        XCTAssertEqual(copy.name, "Modified Copy")

        s.streamContent = TransistorKeys.mimeTypeUnsupported
        XCTAssertFalse(s.isValid)
    }

    func testStationImageStorageAndDeletion() {
        let sampleData = Data([0xFF, 0xD8, 0xFF, 0xD9])
        let largePath = store.saveStationImage(stationUuid: "uuid-img", imageData: sampleData, small: false)
        let smallPath = store.saveStationImage(stationUuid: "uuid-img", imageData: sampleData, small: true)
        XCTAssertNotNil(largePath)
        XCTAssertNotNil(smallPath)

        let station = Station(uuid: "uuid-img", name: "Img FM", streamUris: ["http://img"], image: largePath ?? "", smallImage: smallPath ?? "")
        XCTAssertEqual(store.loadStationImageData(for: station, small: false), sampleData)
        XCTAssertEqual(store.loadStationImageData(for: station, small: true), sampleData)

        store.deleteStationImages(for: ["uuid-img"])
        XCTAssertNil(store.loadStationImageData(for: station, small: false))
        XCTAssertNil(store.loadStationImageData(for: station, small: true))
    }

    func testZipBackupAndRestoreRoundTrip() throws {
        let now = Date()
        let s1 = Station(uuid: "backup-1", starred: true, name: "Backup FM", streamUris: ["http://backup.example.com/live"], streamContent: "audio/mpeg", modificationDate: now)
        XCTAssertTrue(store.saveCollection(Collection(stations: [s1], modificationDate: now)))
        let imgBytes = Data([0x89, 0x50, 0x4E, 0x47, 0x01, 0x02, 0x03])
        _ = store.saveStationImage(stationUuid: "backup-1", imageData: imgBytes, small: true)

        let archiveData = try BackupArchiveService.createBackupArchive(store: store)
        XCTAssertGreaterThan(archiveData.count, 100)
        // Verify PKZIP magic bytes
        XCTAssertEqual(Array(archiveData.prefix(4)), [0x50, 0x4B, 0x03, 0x04])

        // Restore into a fresh root directory
        let restoreRoot = FileManager.default.temporaryDirectory.appendingPathComponent("TransistorRestore-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: restoreRoot) }
        let restoredCount = try BackupArchiveService.restoreBackupArchive(archiveData, into: restoreRoot)
        XCTAssertGreaterThanOrEqual(restoredCount, 2)

        let restoredPrefs = InMemoryPreferencesStore()
        let restoredStore = FileCollectionStore(rootDirectory: restoreRoot, preferences: restoredPrefs)
        let restoredCollection = restoredStore.loadCollection()
        XCTAssertEqual(restoredCollection.stations.count, 1)
        XCTAssertEqual(restoredCollection.stations[0].name, "Backup FM")
        XCTAssertEqual(restoredCollection.stations[0].uuid, "backup-1")
        XCTAssertEqual(restoredStore.loadStationImageData(for: restoredCollection.stations[0], small: true), imgBytes)
    }

    func testZipSlipTraversalIsRejected() throws {
        let maliciousEntry = ZipEntryItem(path: "../escaped.txt", data: Data("evil".utf8))
        let archive = ZipArchiveCodec.encode(entries: [maliciousEntry])
        let dest = tempRoot.appendingPathComponent("target", isDirectory: true)
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)

        XCTAssertThrowsError(try BackupArchiveService.restoreBackupArchive(archive, into: dest)) { error in
            XCTAssertEqual(error as? BackupArchiveError, .zipSlipDetected("../escaped.txt"))
        }
    }

    func testFaviconAddressResolution() {
        XCTAssertEqual(FaviconURLResolver.faviconAddress(for: "http://example.com:8000/stream"), "http://www.example.com/favicon.ico")
        XCTAssertEqual(FaviconURLResolver.faviconAddress(for: "https://www.myserver.org/live"), "http://www.myserver.org/favicon.ico")
        XCTAssertEqual(FaviconURLResolver.faviconAddress(for: "not-a-url"), "")
    }

    func testDateTimeHelpers() {
        let date = Date(timeIntervalSince1970: 1700000000)
        let rfc = DateTimeHelper.convertToRfc2822(date)
        let parsed = DateTimeHelper.convertFromRfc2822(rfc)
        XCTAssertEqual(parsed.timeIntervalSince1970, date.timeIntervalSince1970, accuracy: 1.0)

        XCTAssertEqual(DateTimeHelper.convertToMinutesAndSeconds(milliseconds: 900000), "15:00")
        XCTAssertEqual(DateTimeHelper.convertToMinutesAndSeconds(milliseconds: 65000), "01:05")
        XCTAssertEqual(DateTimeHelper.convertToMinutesAndSeconds(milliseconds: 45000, negativeValue: true), "-00:45")

        XCTAssertEqual(DateTimeHelper.getReadableByteCount(bytes: 512, si: true), "512 B")
        XCTAssertEqual(DateTimeHelper.getReadableByteCount(bytes: 1500, si: true), "1.5 kB")
        XCTAssertEqual(DateTimeHelper.getReadableByteCount(bytes: 2048, si: false), "2.0 KiB")
    }

    func testGsonDateFormatRoundTripEncodingAndDecoding() throws {
        let now = Date(timeIntervalSince1970: 1710510600)
        let gsonStr = DateTimeHelper.convertToGsonFormat(now)
        // Must match upstream Android Gson pattern M/d/yy h:mm a (e.g., "3/15/24 4:30 PM")
        let regex = try NSRegularExpression(pattern: #"^\d{1,2}/\d{1,2}/\d{2} \d{1,2}:\d{2} (AM|PM)$"#)
        let range = NSRange(location: 0, length: gsonStr.utf16.count)
        XCTAssertNotNil(regex.firstMatch(in: gsonStr, range: range), "Unexpected Gson date format: \(gsonStr)")

        let parsed = DateTimeHelper.convertFromGsonFormat(gsonStr)
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.timeIntervalSince1970 ?? 0, now.timeIntervalSince1970, accuracy: 60.0)

        let station = Station(uuid: "gson-1", name: "Gson FM", streamUris: ["http://gson.example.com/s"], streamContent: "audio/mpeg", modificationDate: now)
        let collection = Collection(stations: [station], modificationDate: now)
        let encoded = try store.encodeCollectionJSON(collection)
        let jsonString = String(data: encoded, encoding: .utf8) ?? ""
        XCTAssertTrue(jsonString.contains("modificationDate"))
        // Must encode as Gson string, not ISO8601
        XCTAssertFalse(jsonString.contains("T"))
        let decoded = try store.decodeCollectionJSON(encoded)
        XCTAssertEqual(decoded.stations.count, 1)
        XCTAssertEqual(decoded.stations[0].uuid, "gson-1")
        XCTAssertEqual(decoded.stations[0].modificationDate.timeIntervalSince1970, now.timeIntervalSince1970, accuracy: 60.0)
    }

    // MARK: - ZIP DEFLATE & CRC-32 Tests

    private func deflateRaw(_ input: Data) -> Data {
        guard !input.isEmpty else { return Data() }
        let dstCapacity = max(input.count * 2 + 64, 1024)
        var dst = [UInt8](repeating: 0, count: dstCapacity)
        let src = [UInt8](input)
        let written = dst.withUnsafeMutableBufferPointer { dstPtr in
            src.withUnsafeBufferPointer { srcPtr in
                compression_encode_buffer(
                    dstPtr.baseAddress!,
                    dstCapacity,
                    srcPtr.baseAddress!,
                    src.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }
        return Data(dst.prefix(written))
    }

    private func buildDeflateZip(path: String, payload: Data, corruptCRC: Bool = false) -> Data {
        let nameData = Data(path.utf8)
        let compressed = deflateRaw(payload)
        let crc = corruptCRC ? (ZipArchiveCodec.crc32(payload) ^ 0xDEADBEEF) : ZipArchiveCodec.crc32(payload)
        let compSize = UInt32(compressed.count)
        let uncompSize = UInt32(payload.count)

        var archive = Data()
        archive.appendLE32(0x04034b50)
        archive.appendLE16(20)
        archive.appendLE16(0)
        archive.appendLE16(8) // DEFLATE
        archive.appendLE16(0)
        archive.appendLE16(0)
        archive.appendLE32(crc)
        archive.appendLE32(compSize)
        archive.appendLE32(uncompSize)
        archive.appendLE16(UInt16(nameData.count))
        archive.appendLE16(0)
        archive.append(nameData)
        archive.append(compressed)

        let cdOffset = UInt32(archive.count)
        var cd = Data()
        cd.appendLE32(0x02014b50)
        cd.appendLE16(20)
        cd.appendLE16(20)
        cd.appendLE16(0)
        cd.appendLE16(8) // DEFLATE
        cd.appendLE16(0)
        cd.appendLE16(0)
        cd.appendLE32(crc)
        cd.appendLE32(compSize)
        cd.appendLE32(uncompSize)
        cd.appendLE16(UInt16(nameData.count))
        cd.appendLE16(0)
        cd.appendLE16(0)
        cd.appendLE16(0)
        cd.appendLE16(0)
        cd.appendLE32(0)
        cd.appendLE32(0)
        cd.append(nameData)

        let cdSize = UInt32(cd.count)
        archive.append(cd)
        archive.appendLE32(0x06054b50)
        archive.appendLE16(0)
        archive.appendLE16(0)
        archive.appendLE16(1)
        archive.appendLE16(1)
        archive.appendLE32(cdSize)
        archive.appendLE32(cdOffset)
        archive.appendLE16(0)
        return archive
    }

    func testZipDeflateRoundTripZeroByteAndCRCMismatch() throws {
        let payload = Data(String(repeating: "Transistor DEFLATE verification payload ", count: 20).utf8)
        let archive = buildDeflateZip(path: "collection/collection.json", payload: payload)
        let decoded = try ZipArchiveCodec.decode(archive)
        XCTAssertEqual(decoded.count, 1)
        XCTAssertEqual(decoded[0].path, "collection/collection.json")
        XCTAssertEqual(decoded[0].data, payload)

        // Valid 0-byte DEFLATE entry
        let emptyArchive = buildDeflateZip(path: "images/empty.bin", payload: Data())
        let decodedEmpty = try ZipArchiveCodec.decode(emptyArchive)
        XCTAssertEqual(decodedEmpty.count, 1)
        XCTAssertEqual(decodedEmpty[0].data, Data())

        // Corrupted CRC-32 must be rejected cleanly
        let corruptArchive = buildDeflateZip(path: "collection/bad.json", payload: payload, corruptCRC: true)
        XCTAssertThrowsError(try ZipArchiveCodec.decode(corruptArchive)) { error in
            XCTAssertEqual(error as? BackupArchiveError, .crcMismatch("collection/bad.json"))
        }
    }
}

private extension Data {
    mutating func appendLE16(_ value: UInt16) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
    mutating func appendLE32(_ value: UInt32) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
}
