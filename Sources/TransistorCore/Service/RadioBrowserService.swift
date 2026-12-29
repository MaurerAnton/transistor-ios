// SPDX-License-Identifier: AGPL-3.0-only
//
//  RadioBrowserService.swift
//  TransistorCore
//
//  Full Radio-Browser.info API client ported from
//  RadioBrowserResult.kt, RadioBrowserSearch.kt, and NetworkHelper.getRadioBrowserServer.
//

import Foundation

public enum RadioBrowserSearchType: String, Sendable {
    case byKeyword = "keyword"
    case byUuid = "uuid"
}

public struct RadioBrowserResult: Codable, Equatable, Identifiable {
    public var changeuuid: String
    public var stationuuid: String
    public var name: String
    public var url: String
    public var url_resolved: String
    public var homepage: String
    public var favicon: String
    public var tags: String
    public var country: String
    public var countrycode: String
    public var state: String
    public var language: String
    public var codec: String
    public var bitrate: Int
    public var hls: Int
    public var votes: Int
    public var clickcount: Int
    public var lastcheckok: Int

    public var id: String { stationuuid }

    private enum CodingKeys: String, CodingKey {
        case changeuuid, stationuuid, name, url, url_resolved, homepage, favicon
        case tags, country, countrycode, state, language, codec, bitrate
        case hls, votes, clickcount, lastcheckok
    }

    public init(
        changeuuid: String = "",
        stationuuid: String = "",
        name: String = "",
        url: String = "",
        url_resolved: String = "",
        homepage: String = "",
        favicon: String = "",
        tags: String = "",
        country: String = "",
        countrycode: String = "",
        state: String = "",
        language: String = "",
        codec: String = "",
        bitrate: Int = 0,
        hls: Int = 0,
        votes: Int = 0,
        clickcount: Int = 0,
        lastcheckok: Int = 1
    ) {
        self.changeuuid = changeuuid
        self.stationuuid = stationuuid
        self.name = name
        self.url = url
        self.url_resolved = url_resolved
        self.homepage = homepage
        self.favicon = favicon
        self.tags = tags
        self.country = country
        self.countrycode = countrycode
        self.state = state
        self.language = language
        self.codec = codec
        self.bitrate = bitrate
        self.hls = hls
        self.votes = votes
        self.clickcount = clickcount
        self.lastcheckok = lastcheckok
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.changeuuid = (try? c.decodeIfPresent(String.self, forKey: .changeuuid)) ?? ""
        self.stationuuid = (try? c.decodeIfPresent(String.self, forKey: .stationuuid)) ?? ""
        self.name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        self.url = (try? c.decodeIfPresent(String.self, forKey: .url)) ?? ""
        self.url_resolved = (try? c.decodeIfPresent(String.self, forKey: .url_resolved)) ?? ""
        self.homepage = (try? c.decodeIfPresent(String.self, forKey: .homepage)) ?? ""
        self.favicon = (try? c.decodeIfPresent(String.self, forKey: .favicon)) ?? ""
        self.tags = (try? c.decodeIfPresent(String.self, forKey: .tags)) ?? ""
        self.country = (try? c.decodeIfPresent(String.self, forKey: .country)) ?? ""
        self.countrycode = (try? c.decodeIfPresent(String.self, forKey: .countrycode)) ?? ""
        self.state = (try? c.decodeIfPresent(String.self, forKey: .state)) ?? ""
        self.language = (try? c.decodeIfPresent(String.self, forKey: .language)) ?? ""
        self.codec = (try? c.decodeIfPresent(String.self, forKey: .codec)) ?? ""
        self.bitrate = (try? c.decodeIfPresent(Int.self, forKey: .bitrate)) ?? 0
        self.hls = (try? c.decodeIfPresent(Int.self, forKey: .hls)) ?? 0
        self.votes = (try? c.decodeIfPresent(Int.self, forKey: .votes)) ?? 0
        self.clickcount = (try? c.decodeIfPresent(Int.self, forKey: .clickcount)) ?? 0
        self.lastcheckok = (try? c.decodeIfPresent(Int.self, forKey: .lastcheckok)) ?? 1
    }

    /// Converts RadioBrowserResult to a Transistor Station (matches RadioBrowserResult.toStation).
    public func toStation(now: Date = Date()) -> Station {
        let primaryUri = url_resolved.isEmpty ? url : url_resolved
        let cleanedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = cleanedName.isEmpty ? primaryUri : cleanedName
        let resolvedContent: String = {
            if !codec.isEmpty {
                let c = codec.uppercased()
                if c.contains("MP3") { return TransistorKeys.mimeTypeMpeg }
                if c.contains("AAC") { return "audio/aac" }
                if c.contains("OGG") || c.contains("OPUS") { return "audio/ogg" }
            }
            if hls == 1 { return TransistorKeys.mimeTypeHls }
            return TransistorKeys.mimeTypeUnsupported
        }()
        return Station(
            starred: false,
            name: finalName,
            nameManuallySet: false,
            streamUris: [primaryUri],
            stream: 0,
            streamContent: resolvedContent,
            homepage: homepage,
            image: "",
            smallImage: "",
            imageColor: -1,
            imageManuallySet: false,
            remoteImageLocation: favicon,
            remoteStationLocation: url.isEmpty ? primaryUri : url,
            modificationDate: now,
            isPlaying: false,
            radioBrowserStationUuid: stationuuid,
            codec: codec,
            bitrate: bitrate,
            radioBrowserChangeUuid: changeuuid
        )
    }
}

public enum RadioBrowserError: Error, LocalizedError, Equatable {
    case invalidQuery
    case networkFailure(String)
    case httpError(Int)
    case invalidResponse
    case decodingFailure(String)
    case allMirrorsFailed

    public var errorDescription: String? {
        switch self {
        case .invalidQuery: return "Search query is empty."
        case .networkFailure(let msg): return "Network error: \(msg)"
        case .httpError(let code): return "Server returned HTTP status \(code)."
        case .invalidResponse: return "Invalid server response."
        case .decodingFailure(let msg): return "Unable to decode station data: \(msg)"
        case .allMirrorsFailed: return "Unable to reach Radio-Browser servers."
        }
    }
}

public protocol RadioBrowserServiceProtocol {
    func searchStations(query: String, type: RadioBrowserSearchType) async throws -> [RadioBrowserResult]
    func clickStation(stationUuid: String) async
    func resolveActiveMirror() async -> String
    func stopSearch()
}

public final class RadioBrowserService: RadioBrowserServiceProtocol, @unchecked Sendable {
    private let session: URLSession
    private let preferences: PreferencesStoring
    private let mirrors: [String]
    private var activeMirror: String
    private var currentTask: URLSessionTask?
    private let lock = NSLock()

    public init(
        session: URLSession = .shared,
        preferences: PreferencesStoring,
        mirrors: [String] = TransistorKeys.radioBrowserApiMirrors
    ) {
        self.session = session
        self.preferences = preferences
        self.mirrors = mirrors.isEmpty ? [TransistorKeys.radioBrowserApiDefault] : mirrors
        let saved = preferences.loadRadioBrowserApiAddress()
        self.activeMirror = mirrors.contains(saved) ? saved : (self.mirrors.first ?? TransistorKeys.radioBrowserApiDefault)
    }

    public func resolveActiveMirror() async -> String {
        // Try any mirror that responds with a 200 to /json/stats or fallback to saved/default
        for mirror in mirrors.shuffled() {
            guard let url = URL(string: "https://\(mirror)/json/stats") else { continue }
            var req = URLRequest(url: url)
            req.httpMethod = "HEAD"
            req.timeoutInterval = 5
            req.setValue(TransistorKeys.userAgent, forHTTPHeaderField: "User-Agent")
            do {
                let (_, response) = try await session.data(for: req)
                if let http = response as? HTTPURLResponse, (200...399).contains(http.statusCode) {
                    lock.lock()
                    activeMirror = mirror
                    lock.unlock()
                    preferences.saveRadioBrowserApiAddress(mirror)
                    return mirror
                }
            } catch {
                continue
            }
        }
        return activeMirror
    }

    public func stopSearch() {
        lock.lock()
        let task = currentTask
        currentTask = nil
        lock.unlock()
        task?.cancel()
    }

    public func searchStations(query: String, type: RadioBrowserSearchType) async throws -> [RadioBrowserResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw RadioBrowserError.invalidQuery }

        let encodedPath: String
        switch type {
        case .byUuid:
            let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? trimmed
            encodedPath = "/json/stations/byuuid/\(encoded)"
        case .byKeyword:
            // Radio-Browser supports name search with URL encoding
            let encodedName = trimmed
                .replacingOccurrences(of: " ", with: "+")
                .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? trimmed
            encodedPath = "/json/stations/search?name=\(encodedName)&hidebroken=true&limit=50"
        }

        let candidateMirrors = candidateMirrorOrder()
        var lastError: Error = RadioBrowserError.allMirrorsFailed

        for mirror in candidateMirrors {
            guard let url = URL(string: "https://\(mirror)\(encodedPath)") else {
                continue
            }
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.timeoutInterval = 30
            request.setValue(TransistorKeys.userAgent, forHTTPHeaderField: "User-Agent")
            request.setValue("application/json", forHTTPHeaderField: "Accept")

            let dataAndResponse: (Data, URLResponse)
            do {
                dataAndResponse = try await perform(request)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = RadioBrowserError.networkFailure(error.localizedDescription)
                continue
            }

            guard let http = dataAndResponse.1 as? HTTPURLResponse else {
                lastError = RadioBrowserError.invalidResponse
                continue
            }

            guard (200...299).contains(http.statusCode) else {
                lastError = RadioBrowserError.httpError(http.statusCode)
                continue
            }

            do {
                let decoder = JSONDecoder()
                let results = try decoder.decode([RadioBrowserResult].self, from: dataAndResponse.0)
                lock.lock()
                activeMirror = mirror
                lock.unlock()
                preferences.saveRadioBrowserApiAddress(mirror)
                return results
            } catch {
                // Sometimes status message JSON array `{"ok": false}` or different shape
                lastError = RadioBrowserError.decodingFailure(error.localizedDescription)
                continue
            }
        }

        throw lastError
    }

    /// Sends a station click to Radio-Browser.info when privacy settings allow it.
    public func clickStation(stationUuid: String) async {
        guard preferences.loadRadioBrowserClickOptIn(), !stationUuid.isEmpty else { return }
        let encoded = stationUuid.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? stationUuid
        guard let url = URL(string: "https://\(activeMirror)/json/url/\(encoded)") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 10
        req.setValue(TransistorKeys.userAgent, forHTTPHeaderField: "User-Agent")
        _ = try? await session.data(for: req)
    }

    private func candidateMirrorOrder() -> [String] {
        lock.lock()
        let current = activeMirror
        lock.unlock()
        var list = [current]
        for m in mirrors where m != current {
            list.append(m)
        }
        return list
    }

    private func perform(_ request: URLRequest) async throws -> (Data, URLResponse) {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let task = self.session.dataTask(with: request) { data, response, error in
                    if let error = error {
                        continuation.resume(throwing: error)
                        return
                    }
                    guard let data = data, let response = response else {
                        continuation.resume(throwing: RadioBrowserError.invalidResponse)
                        return
                    }
                    continuation.resume(returning: (data, response))
                }
                self.lock.lock()
                self.currentTask = task
                self.lock.unlock()
                task.resume()
            }
        } onCancel: {
            self.stopSearch()
        }
    }
}
