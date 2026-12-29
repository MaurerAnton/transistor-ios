// SPDX-License-Identifier: AGPL-3.0-only
//
//  StreamURLValidator.swift
//  TransistorCore
//
//  URL validation, MIME type parsing, and HLS playlist detection.
//

import Foundation

public struct ParsedContentType: Equatable {
    public var type: String
    public var charset: String

    public init(type: String = TransistorKeys.mimeTypeUnsupported, charset: String = TransistorKeys.charsetUndefined) {
        self.type = type
        self.charset = charset
    }
}

public enum StreamURLValidator {
    /// Checks whether a string is a valid HTTP or HTTPS URL (matches Android URLUtil.isValidUrl for web/podcast streams).
    public static func isValidURL(_ candidate: String) -> Bool {
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = components.host,
              !host.isEmpty else {
            return false
        }
        return true
    }

    /// Checks whether a URL points to a localhost / private LAN address.
    public static func isLocalNetworkURL(_ candidate: String) -> Bool {
        guard let host = URL(string: candidate)?.host?.lowercased() else { return false }
        if host == "localhost" || host == "127.0.0.1" || host == "::1" { return true }
        if host.hasPrefix("10.") || host.hasPrefix("192.168.") { return true }
        if host.hasPrefix("172.") {
            let parts = host.split(separator: ".")
            if parts.count >= 2, let second = Int(parts[1]), (16...31).contains(second) {
                return true
            }
        }
        if host.hasSuffix(".local") { return true }
        return false
    }

    /// Checks whether a string ends with (or contains as query/fragment) a supported playlist extension.
    public static func isPlaylistURL(_ candidate: String) -> Bool {
        let lower = candidate.lowercased()
        return TransistorKeys.playlistExtensions.contains { ext in
            lower.hasSuffix(ext) || lower.contains("\(ext)?") || lower.contains("\(ext)#")
        }
    }

    /// Deduces MIME type from a filename or URL path extension (matches FileHelper.getContentTypeFromExtension).
    public static func contentTypeFromExtension(_ fileName: String) -> String {
        let lower = fileName.lowercased()
        if lower.hasSuffix(".m3u") || lower.hasSuffix(".m3u8") { return TransistorKeys.mimeTypeM3U }
        if lower.hasSuffix(".pls") { return TransistorKeys.mimeTypePls }
        if lower.hasSuffix(".png") { return TransistorKeys.mimeTypePng }
        if lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg") { return TransistorKeys.mimeTypeJpg }
        if lower.hasSuffix(".ico") { return "image/x-icon" }
        return TransistorKeys.mimeTypeUnsupported
    }

    /// Parses a raw Content-Type header (e.g. "audio/mpeg; charset=UTF-8") into type and charset.
    public static func parseContentTypeHeader(_ header: String) -> ParsedContentType {
        var result = ParsedContentType()
        let parts = header.components(separatedBy: ";")
        for (index, rawPart) in parts.enumerated() {
            let part = rawPart.trimmingCharacters(in: .whitespacesAndNewlines)
            if index == 0 && !part.isEmpty {
                result.type = part.lowercased()
            } else if part.lowercased().hasPrefix("charset=") {
                result.charset = String(part.dropFirst("charset=".count)).trimmingCharacters(in: .whitespaces)
            }
        }
        return result
    }

    /// Extracts filename from a Content-Disposition header (e.g. `attachment; filename="stream.m3u"`).
    public static func extractFileNameFromContentDisposition(_ header: String) -> String? {
        guard let range = header.range(of: "filename=", options: .caseInsensitive) else { return nil }
        let after = header[range.upperBound...]
        let value = after.split(separator: ";").first.map(String.init) ?? String(after)
        let cleaned = value.trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
        return cleaned.isEmpty ? nil : cleaned
    }

    /// Checks if the first lines of a playlist body indicate an HLS stream (`#EXT-X-`).
    public static func isHLSPlaylistLines(_ lines: [String]) -> Bool {
        let prefix = lines.prefix(20)
        return prefix.contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix("#EXT-X-") }
    }

    /// Normalizes a raw stream MIME type when servers return generic octet-stream or mislabel M3U for HLS.
    public static func normalizeStreamContentType(
        headerType: String,
        bodyLines: [String] = [],
        contentDisposition: String? = nil
    ) -> String {
        var normalized = headerType.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        if normalized.contains(TransistorKeys.mimeTypeOctetStream), let disposition = contentDisposition {
            if let fileName = extractFileNameFromContentDisposition(disposition) {
                let deduced = contentTypeFromExtension(fileName)
                if deduced != TransistorKeys.mimeTypeUnsupported {
                    normalized = deduced
                }
            }
        }

        if TransistorKeys.mimeTypesM3U.contains(normalized) && isHLSPlaylistLines(bodyLines) {
            return TransistorKeys.mimeTypeHls
        }

        return normalized
    }
}
