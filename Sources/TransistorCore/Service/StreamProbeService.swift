// SPDX-License-Identifier: AGPL-3.0-only
//
//  StreamProbeService.swift
//  TransistorCore
//
//  Content-type detection, redirect following, playlist downloading,
//  station creation from URL/file, and direct address validation ported from
//  NetworkHelper.kt, CollectionHelper.createStationsFromUrl, DirectInputCheck.kt.
//

import Foundation

public enum StreamProbeError: Error, LocalizedError, Equatable {
    case invalidURL
    case tooManyRedirects
    case httpError(Int)
    case networkFailure(String)
    case localNetworkBlocked

    public var errorDescription: String? {
        switch self {
        case .invalidURL: return "Not a valid URL."
        case .tooManyRedirects: return "Too many redirects."
        case .httpError(let code): return "Server returned HTTP \(code)."
        case .networkFailure(let msg): return "Connection failed: \(msg)"
        case .localNetworkBlocked:
            return "Can't connect. Local stream? Turn on Allow Local Streams in Settings."
        }
    }
}

public struct StreamProbeResult: Equatable {
    public let contentType: ParsedContentType
    public let finalURL: String
    public let icyName: String
    public let icyGenre: String
    public let icyDescription: String
    public let icyBitrate: Int?
    public let playlistLines: [String]
}

public protocol StreamProbingProtocol {
    func probeURL(_ urlString: String, allowLocalNetwork: Bool) async throws -> StreamProbeResult
    func downloadPlaylistLines(_ urlString: String) async throws -> [String]
}

public final class StreamProbeService: StreamProbingProtocol, @unchecked Sendable {
    private let session: URLSession
    private let maxRedirects: Int

    public init(session: URLSession = .shared, maxRedirects: Int = 5) {
        self.session = session
        self.maxRedirects = maxRedirects
    }

    public func probeURL(_ urlString: String, allowLocalNetwork: Bool = false) async throws -> StreamProbeResult {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard StreamURLValidator.isValidURL(trimmed) else {
            throw StreamProbeError.invalidURL
        }
        if !allowLocalNetwork && StreamURLValidator.isLocalNetworkURL(trimmed) {
            throw StreamProbeError.localNetworkBlocked
        }

        var currentURLString = trimmed
        var redirectCount = 0

        while true {
            guard let url = URL(string: currentURLString) else {
                throw StreamProbeError.invalidURL
            }
            var request = URLRequest(url: url)
            // Use ranged GET so Icecast/Shoutcast servers that ignore HEAD still return headers + initial playlist lines
            request.httpMethod = "GET"
            request.setValue("bytes=0-4095", forHTTPHeaderField: "Range")
            request.setValue(TransistorKeys.userAgent, forHTTPHeaderField: "User-Agent")
            request.timeoutInterval = 15

            let data: Data
            let response: URLResponse
            do {
                (data, response) = try await session.data(for: request)
            } catch {
                throw StreamProbeError.networkFailure(error.localizedDescription)
            }

            guard let http = response as? HTTPURLResponse else {
                throw StreamProbeError.networkFailure("Non-HTTP response")
            }

            // Manual redirect handling matching NetworkHelper.createConnection (max 5 redirects)
            if [301, 302, 303, 307, 308].contains(http.statusCode),
               let location = http.value(forHTTPHeaderField: "Location"),
               let nextURL = URL(string: location, relativeTo: url)?.absoluteURL {
                redirectCount += 1
                if redirectCount > maxRedirects {
                    throw StreamProbeError.tooManyRedirects
                }
                currentURLString = nextURL.absoluteString
                continue
            }

            guard (200...299).contains(http.statusCode) else {
                throw StreamProbeError.httpError(http.statusCode)
            }

            let rawHeader = http.value(forHTTPHeaderField: "Content-Type") ?? ""
            var parsed = StreamURLValidator.parseContentTypeHeader(rawHeader)
            let contentDisposition = http.value(forHTTPHeaderField: "Content-Disposition")

            // Extract text lines (up to 20) if body looks like text playlist/headers
            var bodyLines: [String] = []
            if !data.isEmpty {
                let prefixData = data.prefix(4096)
                if let text = String(data: prefixData, encoding: .utf8) ?? String(data: prefixData, encoding: .isoLatin1) {
                    if !transistor_looksLikeBinary(text) {
                        bodyLines = text
                            .replacingOccurrences(of: "\r\n", with: "\n")
                            .replacingOccurrences(of: "\r", with: "\n")
                            .components(separatedBy: "\n")
                            .prefix(100)
                            .map { String($0) }
                    }
                }
            }

            parsed.type = StreamURLValidator.normalizeStreamContentType(
                headerType: parsed.type,
                bodyLines: bodyLines,
                contentDisposition: contentDisposition
            )

            let icyName = http.value(forHTTPHeaderField: "icy-name") ?? ""
            let icyGenre = http.value(forHTTPHeaderField: "icy-genre") ?? ""
            let icyDesc = http.value(forHTTPHeaderField: "icy-description") ?? ""
            let icyBr = http.value(forHTTPHeaderField: "icy-br").flatMap { Int($0) }

            return StreamProbeResult(
                contentType: parsed,
                finalURL: currentURLString,
                icyName: icyName,
                icyGenre: icyGenre,
                icyDescription: icyDesc,
                icyBitrate: icyBr,
                playlistLines: bodyLines
            )
        }
    }

    /// Downloads playlist lines (up to 100 lines, max 2000 chars per line, matching NetworkHelper.downloadPlaylist).
    public func downloadPlaylistLines(_ urlString: String) async throws -> [String] {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard StreamURLValidator.isValidURL(trimmed), let url = URL(string: trimmed) else {
            throw StreamProbeError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        request.setValue(TransistorKeys.userAgent, forHTTPHeaderField: "User-Agent")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw StreamProbeError.networkFailure(error.localizedDescription)
        }

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw StreamProbeError.httpError(http.statusCode)
        }

        let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
        let lines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
            .prefix(100)
            .map { String($0.prefix(2000)) }
        return Array(lines)
    }
}

private func transistor_looksLikeBinary(_ text: String) -> Bool {
    guard !text.isEmpty else { return false }
    var nonPrintable = 0
    for scalar in text.unicodeScalars.prefix(256) {
        if scalar.value < 9 || (scalar.value > 13 && scalar.value < 32) {
            nonPrintable += 1
        }
    }
    return nonPrintable > 8
}

/// Creates stations from a remote URL, local playlist file content, or direct stream URL.
/// Mirrors CollectionHelper.createStationsFromUrl & createStationListFromContentUri.
public enum StationURLFactory {
    public static func createStations(
        from urlString: String,
        lastCheckedAddress: String = "",
        probeService: StreamProbingProtocol,
        allowLocalNetwork: Bool = true,
        contentTypeDetector: ((String) async -> String)? = nil,
        now: Date = Date()
    ) async throws -> [Station] {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard StreamURLValidator.isValidURL(trimmed) else {
            return []
        }

        let probe = try await probeService.probeURL(trimmed, allowLocalNetwork: allowLocalNetwork)
        let mime = probe.contentType.type.lowercased()
        let baseURL = URL(string: probe.finalURL)

        // CASE: M3U playlist detected
        if TransistorKeys.mimeTypesM3U.contains(mime) {
            let lines = probe.playlistLines.isEmpty
                ? try await probeService.downloadPlaylistLines(probe.finalURL)
                : probe.playlistLines
            let text = lines.joined(separator: "\n")
            if let detector = contentTypeDetector {
                let entries = M3UParser.parseEntries(text: text, baseURL: baseURL)
                var detected: [String: String] = [:]
                for entry in entries {
                    detected[entry.streamUri] = await detector(entry.streamUri)
                }
                return M3UParser.parseStations(
                    text: text,
                    baseURL: baseURL,
                    now: now,
                    contentTypeDetector: { detected[$0] ?? TransistorKeys.mimeTypeUnsupported }
                )
            }
            return M3UParser.parseStations(text: text, baseURL: baseURL, now: now)
        }

        // CASE: PLS playlist detected
        if TransistorKeys.mimeTypesPLS.contains(mime) {
            let lines = probe.playlistLines.isEmpty
                ? try await probeService.downloadPlaylistLines(probe.finalURL)
                : probe.playlistLines
            let text = lines.joined(separator: "\n")
            if let detector = contentTypeDetector {
                let entries = PLSParser.parseEntries(text: text, baseURL: baseURL)
                var detected: [String: String] = [:]
                for entry in entries {
                    detected[entry.streamUri] = await detector(entry.streamUri)
                }
                return PLSParser.parseStations(
                    text: text,
                    baseURL: baseURL,
                    now: now,
                    contentTypeDetector: { detected[$0] ?? TransistorKeys.mimeTypeUnsupported }
                )
            }
            return PLSParser.parseStations(text: text, baseURL: baseURL, now: now)
        }

        // CASE: Direct audio stream address
        if TransistorKeys.isSupportedStreamMimeType(mime) {
            if lastCheckedAddress == trimmed {
                return []
            }
            let resolvedUri = probe.finalURL.isEmpty ? trimmed : probe.finalURL
            var name = probe.icyName.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty { name = trimmed }
            let station = Station(
                name: name,
                streamUris: [resolvedUri],
                stream: 0,
                streamContent: mime,
                homepage: probe.icyDescription,
                remoteStationLocation: trimmed,
                modificationDate: now,
                codec: mime == TransistorKeys.mimeTypeHls ? "HLS" : "",
                bitrate: probe.icyBitrate ?? 0
            )
            return [station]
        }

        return []
    }

    /// Creates stations from local playlist text (M3U/PLS) with filename fallback.
    public static func createStationsFromLocalPlaylist(
        content: String,
        fileName: String,
        mimeTypeHint: String? = nil,
        contentTypeDetector: ((String) -> String)? = nil,
        now: Date = Date()
    ) -> [Station] {
        let contentLower = content.lowercased()
        let detectedMime: String = {
            if let hint = mimeTypeHint, hint != TransistorKeys.mimeTypeUnsupported {
                return hint.lowercased()
            }
            if contentLower.contains("[playlist]") {
                return TransistorKeys.mimeTypePls
            }
            return StreamURLValidator.contentTypeFromExtension(fileName)
        }()

        var stations: [Station] = []
        if TransistorKeys.mimeTypesPLS.contains(detectedMime) || contentLower.contains("[playlist]") {
            stations = PLSParser.parseStations(text: content, now: now, contentTypeDetector: contentTypeDetector)
        } else {
            stations = M3UParser.parseStations(text: content, now: now, contentTypeDetector: contentTypeDetector)
        }

        let fallbackName = (fileName as NSString).deletingPathExtension
        if !fallbackName.isEmpty && stations.count == 1 && (stations[0].name.isEmpty || stations[0].name == stations[0].getStreamUri()) {
            stations[0].name = fallbackName
        }
        return stations
    }
}
