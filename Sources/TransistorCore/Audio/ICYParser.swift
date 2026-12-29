// SPDX-License-Identifier: AGPL-3.0-only
//
//  ICYParser.swift
//  TransistorCore
//
//  ICY / IceCast stream title parsing and metadata history management ported from
//  AudioHelper.kt and BasePlayerService.updateMetadata / MainActivityLayoutHolder.
//

import Foundation

public enum ICYMetadataParser {
    /// Extracts `StreamTitle='...'` from an ICY metadata string, handling escaped quotes and HTML entities.
    public static func parseStreamTitle(from icyString: String) -> String? {
        // Handle both StreamTitle='...' and StreamTitle="..." variants
        if let range = icyString.range(of: "StreamTitle='") {
            let rest = icyString[range.upperBound...]
            var result = ""
            var escaped = false
            for ch in rest {
                if escaped {
                    result.append(ch)
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "'" {
                    let cleaned = sanitizeMetadata(result)
                    return cleaned.isEmpty ? nil : cleaned
                } else {
                    result.append(ch)
                }
            }
            let cleaned = sanitizeMetadata(result)
            return cleaned.isEmpty ? nil : cleaned
        }

        if let range = icyString.range(of: "StreamTitle=\"") {
            let rest = icyString[range.upperBound...]
            if let endQuote = rest.firstIndex(of: "\"") {
                var raw = String(rest[..<endQuote])
                raw = raw.replacingOccurrences(of: "\\\"", with: "\"")
                    .replacingOccurrences(of: "\\'", with: "'")
                let cleaned = sanitizeMetadata(raw)
                return cleaned.isEmpty ? nil : cleaned
            }
        }

        return nil
    }

    /// Decodes HTML entities, trims whitespace, and truncates to Keys.DEFAULT_MAX_LENGTH_OF_METADATA_ENTRY (127).
    public static func sanitizeMetadata(_ raw: String) -> String {
        let decoded = decodeHTMLEntities(raw)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if decoded.isEmpty { return "" }
        return String(decoded.prefix(TransistorKeys.defaultMaxLengthOfMetadataEntry))
    }

    /// Decodes the most common HTML entities found in broadcast ICY titles.
    public static func decodeHTMLEntities(_ input: String) -> String {
        var text = input
        let replacements: [(String, String)] = [
            ("&amp;", "&"),
            ("&apos;", "'"),
            ("&#39;", "'"),
            ("&quot;", "\""),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&nbsp;", " ")
        ]
        for (entity, char) in replacements {
            text = text.replacingOccurrences(of: entity, with: char, options: .caseInsensitive)
        }
        return text
    }

    /// Extracts ICY metadata from a MediaPlayer timed metadata asset property list dictionary.
    public static func parseTimedMetadataUserInfo(_ userInfo: [AnyHashable: Any]) -> [String] {
        var results: [String] = []
        // AVPlayer exposes icy metadata directly or under "ICY-Metadata" / "StreamTitle"
        if let icy = userInfo["ICY-Metadata"] as? String,
           let title = parseStreamTitle(from: icy) {
            results.append(title)
        }
        if let streamTitle = userInfo["StreamTitle"] as? String {
            let cleaned = sanitizeMetadata(streamTitle)
            if !cleaned.isEmpty { results.append(cleaned) }
        }
        if let title = userInfo["title"] as? String {
            let cleaned = sanitizeMetadata(title)
            if !cleaned.isEmpty && !results.contains(cleaned) { results.append(cleaned) }
        }
        return results
    }
}

/// Maintains a deduplicated, capped FIFO history of currently-playing metadata entries.
public final class MetadataHistoryStore {
    private let maxEntries: Int
    private let preferences: PreferencesStoring
    private var entries: [String]
    private var position: Int

    public init(preferences: PreferencesStoring, maxEntries: Int = TransistorKeys.defaultSizeOfMetadataHistory) {
        self.preferences = preferences
        self.maxEntries = max(1, maxEntries)
        self.entries = preferences.loadMetadataHistory()
        self.position = max(0, self.entries.count - 1)
    }

    public var allEntries: [String] { entries }
    public var currentIndex: Int { position }

    public var currentEntry: String? {
        guard !entries.isEmpty else { return nil }
        let safeIdx = max(0, min(position, entries.count - 1))
        return entries[safeIdx]
    }

    public var latestEntry: String? { entries.last }

    /// Appends a new metadata string, removing duplicates and enforcing maxEntries (matches BasePlayerService.updateMetadata).
    @discardableResult
    public func record(_ rawMetadata: String) -> String? {
        let cleaned = ICYMetadataParser.sanitizeMetadata(rawMetadata)
        guard !cleaned.isEmpty else { return latestEntry }
        entries.removeAll { $0 == cleaned }
        entries.append(cleaned)
        if entries.count > maxEntries {
            entries.removeFirst(entries.count - maxEntries)
        }
        position = entries.count - 1
        preferences.saveMetadataHistory(entries)
        return cleaned
    }

    public func reloadFromPreferences() {
        entries = preferences.loadMetadataHistory()
        position = max(0, entries.count - 1)
    }

    /// Navigates to the previous metadata entry, wrapping around to the end.
    public func previous() -> String? {
        guard !entries.isEmpty else { return nil }
        if position > 0 {
            position -= 1
        } else {
            position = entries.count - 1
        }
        return entries[position]
    }

    /// Navigates to the next metadata entry, wrapping around to the start.
    public func next() -> String? {
        guard !entries.isEmpty else { return nil }
        if position < entries.count - 1 {
            position += 1
        } else {
            position = 0
        }
        return entries[position]
    }

    /// Formats full history for clipboard copy (matches MainActivityLayoutHolder.copyMetadataHistoryToClipboard).
    public func formattedClipboardText() -> String {
        entries.map { "\($0.trimmingCharacters(in: .whitespacesAndNewlines))\n" }.joined()
    }

    public func clear() {
        entries = []
        position = 0
        preferences.saveMetadataHistory([])
    }
}
