// SPDX-License-Identifier: AGPL-3.0-only
//
//  BackupArchiveService.swift
//  TransistorCore
//
//  Pure-Swift ZIP backup/restore of Transistor's collection and station images,
//  ported from BackupHelper.kt including zip-slip path traversal protection.
//

import Foundation
import Compression

public struct ZipEntryItem: Equatable {
    public let path: String
    public let data: Data
    public let modificationDate: Date

    public init(path: String, data: Data, modificationDate: Date = Date()) {
        self.path = path
        self.data = data
        self.modificationDate = modificationDate
    }
}

public enum BackupArchiveError: Error, LocalizedError, Equatable {
    case invalidArchive
    case zipSlipDetected(String)
    case compressionFailed
    case crcMismatch(String)

    public var errorDescription: String? {
        switch self {
        case .invalidArchive: return "The archive file is invalid or corrupted."
        case .zipSlipDetected(let path): return "Unsafe archive entry path: \(path)"
        case .compressionFailed: return "Unable to decompress archive entry."
        case .crcMismatch(let path): return "Checksum mismatch for archive entry: \(path)"
        }
    }
}

/// Creates and extracts standard ZIP archives (STORE method, CRC-32 validated, plus DEFLATE read support via Compression).
public enum ZipArchiveCodec {
    private static let crcTable: [UInt32] = {
        var table = [UInt32](repeating: 0, count: 256)
        for i in 0..<256 {
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
            }
            table[i] = c
        }
        return table
    }()

    public static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            let idx = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = crcTable[idx] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }

    /// Packs entries into a valid ZIP binary using STORE (compression method 0).
    public static func encode(entries: [ZipEntryItem]) -> Data {
        var archive = Data()
        var centralDirectory = Data()

        for entry in entries {
            let nameData = Data(entry.path.utf8)
            let crc = crc32(entry.data)
            let size = UInt32(entry.data.count)
            let localOffset = UInt32(archive.count)
            let dosTimeDate = dosDateTime(from: entry.modificationDate)

            // Local file header signature 0x04034b50
            archive.appendLE(UInt32(0x04034b50))
            archive.appendLE(UInt16(20)) // version needed to extract
            archive.appendLE(UInt16(0))  // general purpose bit flag
            archive.appendLE(UInt16(0))  // compression method: STORE
            archive.appendLE(dosTimeDate.time)
            archive.appendLE(dosTimeDate.date)
            archive.appendLE(crc)
            archive.appendLE(size) // compressed size
            archive.appendLE(size) // uncompressed size
            archive.appendLE(UInt16(nameData.count))
            archive.appendLE(UInt16(0)) // extra field length
            archive.append(nameData)
            archive.append(entry.data)

            // Central directory header signature 0x02014b50
            centralDirectory.appendLE(UInt32(0x02014b50))
            centralDirectory.appendLE(UInt16(20)) // version made by
            centralDirectory.appendLE(UInt16(20)) // version needed
            centralDirectory.appendLE(UInt16(0))  // flags
            centralDirectory.appendLE(UInt16(0))  // method STORE
            centralDirectory.appendLE(dosTimeDate.time)
            centralDirectory.appendLE(dosTimeDate.date)
            centralDirectory.appendLE(crc)
            centralDirectory.appendLE(size)
            centralDirectory.appendLE(size)
            centralDirectory.appendLE(UInt16(nameData.count))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(UInt16(0)) // disk number
            centralDirectory.appendLE(UInt16(0)) // internal attrs
            centralDirectory.appendLE(UInt32(0)) // external attrs
            centralDirectory.appendLE(localOffset)
            centralDirectory.append(nameData)
        }

        let cdOffset = UInt32(archive.count)
        let cdSize = UInt32(centralDirectory.count)
        archive.append(centralDirectory)

        // End of central directory record 0x06054b50
        archive.appendLE(UInt32(0x06054b50))
        archive.appendLE(UInt16(0)) // disk number
        archive.appendLE(UInt16(0)) // cd start disk
        archive.appendLE(UInt16(entries.count))
        archive.appendLE(UInt16(entries.count))
        archive.appendLE(cdSize)
        archive.appendLE(cdOffset)
        archive.appendLE(UInt16(0)) // comment length

        return archive
    }

    /// Decodes ZIP entries from an archive binary (supports STORE=0 and DEFLATE=8).
    public static func decode(_ data: Data) throws -> [ZipEntryItem] {
        guard data.count >= 22 else { throw BackupArchiveError.invalidArchive }
        // Locate End of Central Directory record
        let eocdSig: UInt32 = 0x06054b50
        var eocdPos: Int?
        let searchStart = max(0, data.count - 65557)
        var pos = data.count - 22
        while pos >= searchStart {
            if data.readUInt32LE(at: pos) == eocdSig {
                eocdPos = pos
                break
            }
            pos -= 1
        }
        guard let eocd = eocdPos else { throw BackupArchiveError.invalidArchive }

        let entryCount = Int(data.readUInt16LE(at: eocd + 10) ?? 0)
        guard let cdOffset = data.readUInt32LE(at: eocd + 16).map(Int.init) else {
            throw BackupArchiveError.invalidArchive
        }

        var entries: [ZipEntryItem] = []
        var cursor = cdOffset
        let cdSig: UInt32 = 0x02014b50

        for _ in 0..<entryCount {
            guard cursor + 46 <= data.count, data.readUInt32LE(at: cursor) == cdSig else {
                throw BackupArchiveError.invalidArchive
            }
            let method = data.readUInt16LE(at: cursor + 10) ?? 0
            let expectedCRC32 = data.readUInt32LE(at: cursor + 16) ?? 0
            let compSize = Int(data.readUInt32LE(at: cursor + 20) ?? 0)
            let uncompSize = Int(data.readUInt32LE(at: cursor + 24) ?? 0)
            let nameLen = Int(data.readUInt16LE(at: cursor + 28) ?? 0)
            let extraLen = Int(data.readUInt16LE(at: cursor + 30) ?? 0)
            let commentLen = Int(data.readUInt16LE(at: cursor + 32) ?? 0)
            let localOffset = Int(data.readUInt32LE(at: cursor + 42) ?? 0)

            guard cursor + 46 + nameLen <= data.count else { throw BackupArchiveError.invalidArchive }
            let nameData = data.subdata(in: (cursor + 46)..<(cursor + 46 + nameLen))
            let path = String(data: nameData, encoding: .utf8) ?? ""
            cursor += 46 + nameLen + extraLen + commentLen

            if path.hasSuffix("/") { continue }

            // Read local file header to locate payload start
            guard localOffset + 30 <= data.count, data.readUInt32LE(at: localOffset) == 0x04034b50 else {
                throw BackupArchiveError.invalidArchive
            }
            let localNameLen = Int(data.readUInt16LE(at: localOffset + 26) ?? 0)
            let localExtraLen = Int(data.readUInt16LE(at: localOffset + 28) ?? 0)
            let payloadStart = localOffset + 30 + localNameLen + localExtraLen
            guard payloadStart + compSize <= data.count else { throw BackupArchiveError.invalidArchive }
            let compressed = data.subdata(in: payloadStart..<(payloadStart + compSize))

            let payload: Data
            if method == 0 {
                payload = compressed
            } else if method == 8 {
                payload = try inflateRawDeflate(compressed, expectedSize: uncompSize)
            } else {
                throw BackupArchiveError.compressionFailed
            }

            guard payload.count == uncompSize else {
                throw BackupArchiveError.crcMismatch(path)
            }
            let actualCRC32 = crc32(payload)
            guard actualCRC32 == expectedCRC32 else {
                throw BackupArchiveError.crcMismatch(path)
            }
            entries.append(ZipEntryItem(path: path, data: payload))
        }

        return entries
    }

    /// Resolves an archive entry path safely within destinationFolder (matches BackupHelper.getFile zip-slip defense).
    public static func safeDestinationURL(destinationFolder: URL, entryPath: String) throws -> URL {
        let standardizedBase = destinationFolder.standardizedFileURL.path
        let basePrefix = standardizedBase.hasSuffix("/") ? standardizedBase : standardizedBase + "/"
        let candidate = destinationFolder.appendingPathComponent(entryPath).standardizedFileURL
        let candidatePath = candidate.standardizedFileURL.path
        guard candidatePath.hasPrefix(basePrefix) else {
            throw BackupArchiveError.zipSlipDetected(entryPath)
        }
        return candidate
    }

    private static func inflateRawDeflate(_ data: Data, expectedSize: Int) throws -> Data {
        if expectedSize == 0 {
            // Valid 0-byte deflated entry may carry an empty raw deflate block (0x03 0x00) or no bytes
            if data.isEmpty || data == Data([0x03, 0x00]) {
                return Data()
            }
        }
        guard !data.isEmpty else {
            if expectedSize == 0 { return Data() }
            throw BackupArchiveError.compressionFailed
        }
        let bufferSize = max(expectedSize, data.count * 4, 16384)
        var destination = [UInt8](repeating: 0, count: bufferSize)
        let inputPtr = [UInt8](data)
        let decodedCount = destination.withUnsafeMutableBufferPointer { dstPtr in
            inputPtr.withUnsafeBufferPointer { srcPtr in
                compression_decode_buffer(
                    dstPtr.baseAddress!,
                    bufferSize,
                    srcPtr.baseAddress!,
                    inputPtr.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }
        if decodedCount == 0 && expectedSize == 0 {
            return Data()
        }
        guard decodedCount > 0 else {
            throw BackupArchiveError.compressionFailed
        }
        return Data(destination.prefix(decodedCount))
    }

    private static func dosDateTime(from date: Date) -> (time: UInt16, date: UInt16) {
        let cal = Calendar(identifier: .gregorian)
        let comps = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = max(1980, min(2107, comps.year ?? 2024)) - 1980
        let month = max(1, min(12, comps.month ?? 1))
        let day = max(1, min(31, comps.day ?? 1))
        let hour = max(0, min(23, comps.hour ?? 0))
        let minute = max(0, min(59, comps.minute ?? 0))
        let second = max(0, min(59, comps.second ?? 0)) / 2
        let dosTime = UInt16((hour << 11) | (minute << 5) | second)
        let dosDate = UInt16((year << 9) | (month << 5) | day)
        return (dosTime, dosDate)
    }
}

public enum BackupArchiveService {
    /// Creates a ZIP backup archive of the entire collection directory and images directory.
    public static func createBackupArchive(store: CollectionStorageProtocol, fileManager: FileManager = .default) throws -> Data {
        var entries: [ZipEntryItem] = []
        let base = store.rootDirectory

        func collect(from dirURL: URL, prefix: String) throws {
            guard fileManager.fileExists(atPath: dirURL.path) else { return }
            let items = try fileManager.contentsOfDirectory(at: dirURL, includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey])
            for item in items.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let relPath = prefix + "/" + item.lastPathComponent
                let values = try item.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey])
                if values.isDirectory == true {
                    try collect(from: item, prefix: relPath)
                } else {
                    let data = try Data(contentsOf: item)
                    entries.append(ZipEntryItem(path: relPath, data: data, modificationDate: values.contentModificationDate ?? Date()))
                }
            }
        }

        try collect(from: store.collectionDirectory, prefix: TransistorKeys.folderCollection)
        try collect(from: store.imagesDirectory, prefix: TransistorKeys.folderImages)
        return ZipArchiveCodec.encode(entries: entries)
    }

    /// Restores files from a ZIP backup archive into store.rootDirectory with zip-slip protection.
    @discardableResult
    public static func restoreBackupArchive(_ archiveData: Data, into rootDirectory: URL, fileManager: FileManager = .default) throws -> Int {
        let entries = try ZipArchiveCodec.decode(archiveData)
        // Validate all paths before writing any files
        let targets: [(URL, Data)] = try entries.map { entry in
            let dest = try ZipArchiveCodec.safeDestinationURL(destinationFolder: rootDirectory, entryPath: entry.path)
            return (dest, entry.data)
        }
        try fileManager.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        for (url, data) in targets {
            let parent = url.deletingLastPathComponent()
            try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        }
        return targets.count
    }
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }

    mutating func appendLE(_ value: UInt32) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }

    func readUInt16LE(at offset: Int) -> UInt16? {
        guard offset >= 0, offset + 2 <= count else { return nil }
        let b0 = UInt16(self[offset])
        let b1 = UInt16(self[offset + 1]) << 8
        return b0 | b1
    }

    func readUInt32LE(at offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= count else { return nil }
        let b0 = UInt32(self[offset])
        let b1 = UInt32(self[offset + 1]) << 8
        let b2 = UInt32(self[offset + 2]) << 16
        let b3 = UInt32(self[offset + 3]) << 24
        return b0 | b1 | b2 | b3
    }
}
