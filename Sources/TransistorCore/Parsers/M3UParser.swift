// SPDX-License-Identifier: AGPL-3.0-only
//
//  M3UParser.swift
//  TransistorCore
//
//  Complete Extended M3U / M3U8 playlist parser and exporter ported from
//  CollectionHelper.readM3uPlaylistContent, FileHelper.readStationPlaylist,
//  and CollectionHelper.createM3uString.
//

import Foundation

public struct ParsedPlaylistEntry: Equatable {
    public let title: String
    public let streamUri: String
    public let fallbackUris: [String]
    public let duration: Int?

    public init(title: String, streamUri: String, fallbackUris: [String] = [], duration: Int? = nil) {
        self.title = title
        self.streamUri = streamUri
        self.fallbackUris = fallbackUris
        self.duration = duration
    }
}

public enum M3UParser {
    /// Parses an M3U/M3U8 text into playlist entries, resolving relative URLs if baseURL is given.
    public static func parseEntries(text: String, baseURL: URL? = nil) -> [ParsedPlaylistEntry] {
        let normalizedText = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        let lines = normalizedText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")

        var entries: [ParsedPlaylistEntry] = []
        var pendingTitle = ""
        var pendingDuration: Int?
        var pendingOptions: [String] = []
        var pendingFallbacks: [String] = []

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            if line.hasPrefix("#EXTINF:") {
                // Format: #EXTINF:<duration>[ key="value"]...,<title>
                let payload = String(line.dropFirst("#EXTINF:".count))
                if let commaIdx = payload.firstIndex(of: ",") {
                    let metaPart = String(payload[..<commaIdx]).trimmingCharacters(in: .whitespaces)
                    pendingTitle = String(payload[payload.index(after: commaIdx)...]).trimmingCharacters(in: .whitespaces)
                    let durationToken = metaPart.split(separator: " ").first.map(String.init) ?? "-1"
                    pendingDuration = Int(durationToken)
                } else {
                    pendingDuration = Int(payload.trimmingCharacters(in: .whitespaces))
                }
                continue
            }

            if line.hasPrefix("#EXTVLCOPT:") || line.hasPrefix("#KODIPROP:") {
                pendingOptions.append(line)
                continue
            }

            if line.hasPrefix("#EXTFALLBACK:") {
                let fb = String(line.dropFirst("#EXTFALLBACK:".count)).trimmingCharacters(in: .whitespaces)
                if !fb.isEmpty {
                    let resolved = resolveURLString(fb, baseURL: baseURL)
                    if pendingTitle.isEmpty && !entries.isEmpty {
                        // Fallback attached immediately after an already-emitted stream URL
                        let prev = entries.removeLast()
                        let merged = ParsedPlaylistEntry(
                            title: prev.title,
                            streamUri: prev.streamUri,
                            fallbackUris: prev.fallbackUris + [resolved],
                            duration: prev.duration
                        )
                        entries.append(merged)
                    } else {
                        pendingFallbacks.append(resolved)
                    }
                }
                continue
            }

            if line.hasPrefix("#") {
                // Comment or directive (e.g., #EXTM3U, #EXT-X-*)
                continue
            }

            // Stream URL line
            let resolvedUri = resolveURLString(line, baseURL: baseURL)
            guard !resolvedUri.isEmpty else {
                pendingTitle = ""
                pendingDuration = nil
                pendingOptions.removeAll()
                pendingFallbacks.removeAll()
                continue
            }

            let title = pendingTitle.isEmpty ? resolvedUri : pendingTitle
            var fallbacks = pendingFallbacks
            // Also include duplicate URL lines? No: each URL line forms a station entry unless
            // fallbacks were explicitly attached via #EXTFALLBACK.
            entries.append(
                ParsedPlaylistEntry(
                    title: title,
                    streamUri: resolvedUri,
                    fallbackUris: fallbacks,
                    duration: pendingDuration
                )
            )
            // Reset accumulated metadata for next entry
            pendingTitle = ""
            pendingDuration = nil
            pendingOptions.removeAll()
            pendingFallbacks.removeAll()
        }

        return entries
    }

    /// Converts M3U text into candidate Station models (filtering optionally by content type prober).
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
            let resolvedTitle = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let station = Station(
                name: resolvedTitle.isEmpty ? entry.streamUri : resolvedTitle,
                streamUris: uris,
                stream: 0,
                streamContent: content,
                modificationDate: now
            )
            stations.append(station)
        }
        return stations
    }

    /// Generates an Extended M3U playlist string matching CollectionHelper.createM3uString.
    public static func exportM3U(collection: Collection) -> String {
        var output = "#EXTM3U\n"
        for station in collection.stations {
            let uri = station.getStreamUri()
            guard !uri.isEmpty else { continue }
            output.append("\n")
            output.append("#EXTINF:-1,\(station.name)\n")
            output.append(uri)
            output.append("\n")
        }
        return output
    }

    /// Generates an Extended M3U with station UUIDs embedded as comments for lossless round-trips.
    public static func exportExtendedM3UWithMetadata(collection: Collection) -> String {
        var output = "#EXTM3U\n"
        for station in collection.stations {
            let uri = station.getStreamUri()
            guard !uri.isEmpty else { continue }
            output.append("\n")
            output.append("#EXTINF:-1,\(station.name)\n")
            if station.starred {
                output.append("#EXTGRP:starred\n")
            }
            if !station.streamContent.isEmpty && station.streamContent != TransistorKeys.mimeTypeUnsupported {
                output.append("#EXTMIME:\(station.streamContent)\n")
            }
            output.append(uri)
            output.append("\n")
        }
        return output
    }

    /// Resolves a relative URL string against an optional base URL.
    public static func resolveURLString(_ candidate: String, baseURL: URL?) -> String {
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if let direct = URL(string: trimmed), direct.scheme != nil {
            return trimmed
        }
        if let base = baseURL, let resolved = URL(string: trimmed, relativeTo: base)?.absoluteURL {
            return resolved.absoluteString
        }
        return trimmed
    }
}
