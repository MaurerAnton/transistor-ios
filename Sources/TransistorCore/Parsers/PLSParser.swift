// SPDX-License-Identifier: AGPL-3.0-only
//
//  PLSParser.swift
//  TransistorCore
//
//  Complete PLS playlist parser and generator ported from
//  CollectionHelper.readPlsPlaylistContent and FileHelper.readStationPlaylist.
//

import Foundation

public enum PLSParser {
    /// Parses a PLS playlist text into ParsedPlaylistEntry values.
    /// Handles [playlist], Version=2, NumberOfEntries, FileN, TitleN, LengthN,
    /// case-insensitive keys, and TitleN appearing either before or after FileN.
    public static func parseEntries(text: String, baseURL: URL? = nil) -> [ParsedPlaylistEntry] {
        let normalizedText = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        let lines = normalizedText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")

        var filesByIndex: [Int: String] = [:]
        var titlesByIndex: [Int: String] = [:]
        var lengthsByIndex: [Int: Int] = [:]
        var fallbacksByIndex: [Int: [String]] = [:]
        var order: [Int] = []
        var orderedIndicesWithFile: Set<Int> = []

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix(";"), !line.hasPrefix("#") else { continue }
            guard let equalsIdx = line.firstIndex(of: "=") else { continue }

            let key = String(line[..<equalsIdx]).trimmingCharacters(in: .whitespaces).lowercased()
            let value = String(line[line.index(after: equalsIdx)...]).trimmingCharacters(in: .whitespaces)

            if key == "file" {
                // Unnumbered "File=" fallback -> index 1
                let idx = 1
                filesByIndex[idx] = value
                if !order.contains(idx) { order.append(idx) }
                orderedIndicesWithFile.insert(idx)
            } else if key.hasPrefix("file") {
                let numStr = String(key.dropFirst(4))
                if let num = Int(numStr) {
                    filesByIndex[num] = value
                    if !order.contains(num) { order.append(num) }
                    orderedIndicesWithFile.insert(num)
                }
            } else if key.hasPrefix("title") {
                let numStr = String(key.dropFirst(5))
                if let num = Int(numStr) {
                    titlesByIndex[num] = value
                    if !order.contains(num) { order.append(num) }
                }
            } else if key.hasPrefix("length") {
                let numStr = String(key.dropFirst(6))
                if let num = Int(numStr), let len = Int(value) {
                    lengthsByIndex[num] = len
                    if !order.contains(num) { order.append(num) }
                }
            } else if key.hasPrefix("fallback") {
                let numStr = String(key.dropFirst(8))
                if let num = Int(numStr) {
                    let resolved = M3UParser.resolveURLString(value, baseURL: baseURL)
                    if !resolved.isEmpty {
                        fallbacksByIndex[num, default: []].append(resolved)
                    }
                }
            }
        }

        var entries: [ParsedPlaylistEntry] = []

        // First iterate indices in original appearance order
        for idx in order {
            guard let rawFile = filesByIndex[idx], !rawFile.isEmpty else { continue }
            let resolvedFile = M3UParser.resolveURLString(rawFile, baseURL: baseURL)
            guard !resolvedFile.isEmpty else { continue }
            let rawTitle = titlesByIndex[idx]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let finalTitle = rawTitle.isEmpty ? resolvedFile : rawTitle
            entries.append(
                ParsedPlaylistEntry(
                    title: finalTitle,
                    streamUri: resolvedFile,
                    fallbackUris: fallbacksByIndex[idx] ?? [],
                    duration: lengthsByIndex[idx]
                )
            )
        }

        // Also include any numeric file indices sorted ascending if order missed them
        let missingFileIndices = filesByIndex.keys.filter { !orderedIndicesWithFile.contains($0) }.sorted()
        for idx in missingFileIndices {
            guard let rawFile = filesByIndex[idx], !rawFile.isEmpty else { continue }
            let resolvedFile = M3UParser.resolveURLString(rawFile, baseURL: baseURL)
            let rawTitle = titlesByIndex[idx]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let finalTitle = rawTitle.isEmpty ? resolvedFile : rawTitle
            entries.append(
                ParsedPlaylistEntry(
                    title: finalTitle,
                    streamUri: resolvedFile,
                    fallbackUris: fallbacksByIndex[idx] ?? [],
                    duration: lengthsByIndex[idx]
                )
            )
        }

        return entries
    }

    /// Converts PLS text into Station models.
    public static func parseStations(
        text: String,
        baseURL: URL? = nil,
        now: Date = Date(),
        contentTypeDetector: ((String) -> String)? = nil
    ) -> [Station] {
        let entries = parseEntries(text: text, baseURL: baseURL)
        var stations: [Station] = []
        for entry in entries {
            let detected = contentTypeDetector?(entry.streamUri)
            if let detected = detected {
                let normalized = detected.lowercased()
                if normalized.isEmpty || normalized == TransistorKeys.mimeTypeUnsupported {
                    continue
                }
                if !TransistorKeys.isSupportedStreamMimeType(normalized) {
                    continue
                }
            }
            let content = detected ?? ""
            let uris = [entry.streamUri] + entry.fallbackUris
            let finalName = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
            stations.append(
                Station(
                    name: finalName.isEmpty ? entry.streamUri : finalName,
                    streamUris: uris,
                    stream: 0,
                    streamContent: content,
                    modificationDate: now
                )
            )
        }
        return stations
    }

    /// Generates a PLS v2 playlist string from a Collection.
    public static func exportPLS(collection: Collection) -> String {
        let playable = collection.stations.filter { !$0.getStreamUri().isEmpty }
        var lines = [
            "[playlist]",
            "NumberOfEntries=\(playable.count)"
        ]
        for (offset, station) in playable.enumerated() {
            let idx = offset + 1
            lines.append("File\(idx)=\(station.getStreamUri())")
            lines.append("Title\(idx)=\(station.name)")
            lines.append("Length\(idx)=-1")
        }
        lines.append("Version=2")
        return lines.joined(separator: "\n") + "\n"
    }
}
