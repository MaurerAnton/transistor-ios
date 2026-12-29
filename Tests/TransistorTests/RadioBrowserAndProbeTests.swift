// SPDX-License-Identifier: AGPL-3.0-only
//
//  RadioBrowserAndProbeTests.swift
//  TransistorTests
//
//  Tests for Radio-Browser API search, mirror failover, click opt-in,
//  JSON decoding, StreamProbeService redirects/MIME/HLS detection, and StationUpdater.
//

import XCTest
@testable import TransistorCore

/// Mock URLProtocol intercepting requests for deterministic network tests.
final class MockURLProtocol: URLProtocol {
    static var requestHandler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = MockURLProtocol.requestHandler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class RadioBrowserAndProbeTests: XCTestCase {
    private var mockSession: URLSession!

    override func setUp() {
        super.setUp()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        mockSession = URLSession(configuration: config)
        MockURLProtocol.requestHandler = nil
    }

    override func tearDown() {
        MockURLProtocol.requestHandler = nil
        mockSession = nil
        super.tearDown()
    }

    // MARK: - Radio-Browser API Tests

    func testRadioBrowserKeywordSearchDecodesAndBuildsStation() async throws {
        let json = """
        [
          {
            "changeuuid": "chg-1",
            "stationuuid": "st-1",
            "name": "ByteFM",
            "url": "http://bytefm.example.com/raw",
            "url_resolved": "http://bytefm.example.com/resolved.mp3",
            "homepage": "https://bytefm.example.com",
            "favicon": "https://bytefm.example.com/icon.png",
            "tags": "indie,rock",
            "country": "Germany",
            "countrycode": "DE",
            "codec": "MP3",
            "bitrate": 128,
            "hls": 0,
            "votes": 42,
            "clickcount": 7,
            "lastcheckok": 1
          }
        ]
        """
        MockURLProtocol.requestHandler = { request in
            XCTAssertTrue(request.url!.absoluteString.contains("/json/stations/search?name=Byte+FM"))
            XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), TransistorKeys.userAgent)
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(json.utf8))
        }

        let prefs = InMemoryPreferencesStore()
        let service = RadioBrowserService(session: mockSession, preferences: prefs, mirrors: ["de1.api.radio-browser.info"])
        let results = try await service.searchStations(query: "Byte FM", type: .byKeyword)

        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].stationuuid, "st-1")
        XCTAssertEqual(results[0].name, "ByteFM")
        XCTAssertEqual(results[0].codec, "MP3")
        XCTAssertEqual(results[0].bitrate, 128)

        let station = results[0].toStation()
        XCTAssertEqual(station.name, "ByteFM")
        XCTAssertEqual(station.getStreamUri(), "http://bytefm.example.com/resolved.mp3")
        XCTAssertEqual(station.remoteStationLocation, "http://bytefm.example.com/raw")
        XCTAssertEqual(station.remoteImageLocation, "https://bytefm.example.com/icon.png")
        XCTAssertEqual(station.radioBrowserStationUuid, "st-1")
        XCTAssertEqual(station.radioBrowserChangeUuid, "chg-1")
        XCTAssertEqual(station.codec, "MP3")
        XCTAssertEqual(station.bitrate, 128)
        XCTAssertEqual(station.streamContent, "audio/mpeg")
    }

    func testRadioBrowserSearchByUUIDAndMirrorFallback() async throws {
        let validJSON = """
        [{"changeuuid":"c","stationuuid":"uuid-99","name":"Updated FM","url":"http://u.example.com/s","url_resolved":"http://u.example.com/s","homepage":"","favicon":"","codec":"AAC","bitrate":96}]
        """
        var attempts = 0
        MockURLProtocol.requestHandler = { request in
            attempts += 1
            let host = request.url?.host ?? ""
            if host == "mirror1.test" {
                let resp = HTTPURLResponse(url: request.url!, statusCode: 503, httpVersion: nil, headerFields: nil)!
                return (resp, Data())
            }
            XCTAssertEqual(host, "mirror2.test")
            XCTAssertTrue(request.url!.absoluteString.contains("/json/stations/byuuid/uuid-99"))
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(validJSON.utf8))
        }

        let prefs = InMemoryPreferencesStore()
        let service = RadioBrowserService(session: mockSession, preferences: prefs, mirrors: ["mirror1.test", "mirror2.test"])
        let results = try await service.searchStations(query: "uuid-99", type: .byUuid)

        XCTAssertEqual(attempts, 2)
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].name, "Updated FM")
        XCTAssertEqual(prefs.loadRadioBrowserApiAddress(), "mirror2.test")
    }

    func testRadioBrowserClickOptInRespected() async {
        let prefs = InMemoryPreferencesStore()
        prefs.radioBrowserClickOptIn = false
        var requestCount = 0
        MockURLProtocol.requestHandler = { request in
            requestCount += 1
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data("{\"ok\":true}".utf8))
        }
        let service = RadioBrowserService(session: mockSession, preferences: prefs, mirrors: ["de1.api.radio-browser.info"])
        await service.clickStation(stationUuid: "st-1")
        XCTAssertEqual(requestCount, 0)

        prefs.radioBrowserClickOptIn = true
        await service.clickStation(stationUuid: "st-1")
        XCTAssertEqual(requestCount, 1)
    }

    func testRadioBrowserEmptyQueryThrows() async {
        let service = RadioBrowserService(session: mockSession, preferences: InMemoryPreferencesStore(), mirrors: ["de1.api.radio-browser.info"])
        do {
            _ = try await service.searchStations(query: "   ", type: .byKeyword)
            XCTFail("Expected invalidQuery error")
        } catch {
            XCTAssertEqual(error as? RadioBrowserError, .invalidQuery)
        }
    }

    func testRadioBrowserResultDecodingWithMissingAndNullFields() throws {
        let json = """
        [
          {"stationuuid":"min-1","name":"Minimal","url":"http://min.example.com/s","url_resolved":"","homepage":null,"favicon":null,"codec":null,"bitrate":null}
        ]
        """
        let results = try JSONDecoder().decode([RadioBrowserResult].self, from: Data(json.utf8))
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].stationuuid, "min-1")
        XCTAssertEqual(results[0].name, "Minimal")
        XCTAssertEqual(results[0].bitrate, 0)
        let station = results[0].toStation()
        XCTAssertEqual(station.getStreamUri(), "http://min.example.com/s")
    }

    // MARK: - StreamProbeService Tests

    func testProbeDetectsHLSMislabelledAsM3U() async throws {
        let hlsBody = "#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:10\n"
        MockURLProtocol.requestHandler = { request in
            let headers = ["Content-Type": "audio/x-mpegurl"]
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: headers)!
            return (resp, Data(hlsBody.utf8))
        }
        let probe = StreamProbeService(session: mockSession)
        let result = try await probe.probeURL("https://example.com/live.m3u8")
        XCTAssertEqual(result.contentType.type, TransistorKeys.mimeTypeHls)
    }

    func testProbeFollowsRedirectAndReadsICYHeaders() async throws {
        MockURLProtocol.requestHandler = { request in
            if request.url!.path == "/redirect" {
                let headers = ["Location": "/final-stream"]
                let resp = HTTPURLResponse(url: request.url!, statusCode: 302, httpVersion: nil, headerFields: headers)!
                return (resp, Data())
            }
            let headers = [
                "Content-Type": "audio/mpeg",
                "icy-name": "Cool Jazz Radio",
                "icy-genre": "Jazz",
                "icy-br": "192"
            ]
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: headers)!
            return (resp, Data())
        }
        let probe = StreamProbeService(session: mockSession)
        let result = try await probe.probeURL("https://radio.example.com/redirect")
        XCTAssertEqual(result.contentType.type, "audio/mpeg")
        XCTAssertEqual(result.finalURL, "https://radio.example.com/final-stream")
        XCTAssertEqual(result.icyName, "Cool Jazz Radio")
        XCTAssertEqual(result.icyBitrate, 192)
    }

    func testProbeBlocksLocalNetworkWhenDisallowed() async {
        let probe = StreamProbeService(session: mockSession)
        do {
            _ = try await probe.probeURL("http://192.168.1.20:8000/stream", allowLocalNetwork: false)
            XCTFail("Expected localNetworkBlocked")
        } catch {
            XCTAssertEqual(error as? StreamProbeError, .localNetworkBlocked)
        }
    }

    func testCreateStationsFromURLDirectM3UAndPLS() async throws {
        let m3u = "#EXTM3U\n#EXTINF:-1,Indie 1\nhttp://indie1.example.com/s\n#EXTINF:-1,Indie 2\nhttp://indie2.example.com/s\n"
        MockURLProtocol.requestHandler = { request in
            let headers = ["Content-Type": "audio/x-mpegurl"]
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: headers)!
            return (resp, Data(m3u.utf8))
        }
        let probe = StreamProbeService(session: mockSession)
        let stations = try await StationURLFactory.createStations(from: "https://example.com/all.m3u", probeService: probe)
        XCTAssertEqual(stations.count, 2)
        XCTAssertEqual(stations[0].name, "Indie 1")
        XCTAssertEqual(stations[1].name, "Indie 2")
    }

    func testStationUpdaterRefreshesRadioBrowserStationPreservingManualName() async {
        let now = Date()
        let existing = Station(
            uuid: "local-1",
            starred: true,
            name: "My Custom Name",
            nameManuallySet: true,
            streamUris: ["http://old.example.com/stream"],
            streamContent: "audio/mpeg",
            remoteStationLocation: "http://old.example.com/raw",
            modificationDate: now,
            radioBrowserStationUuid: "rb-uuid-1",
            codec: "MP3",
            bitrate: 128
        )
        let collection = Collection(stations: [existing], modificationDate: now)

        let prefs = InMemoryPreferencesStore()
        let service = RadioBrowserService(session: mockSession, preferences: prefs, mirrors: ["de1.api.radio-browser.info"])
        MockURLProtocol.requestHandler = { request in
            let json = """
            [{"changeuuid":"c2","stationuuid":"rb-uuid-1","name":"Server Name","url":"http://new.example.com/raw","url_resolved":"http://new.example.com/stream","homepage":"https://new.example.com","favicon":"https://new.example.com/fav.png","codec":"AAC","bitrate":256}]
            """
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(json.utf8))
        }

        let updater = StationUpdater(radioBrowser: service, probeService: StreamProbeService(session: mockSession), preferences: prefs)
        let (updated, outcome) = await updater.updateCollection(collection)
        XCTAssertEqual(outcome.updatedCount, 1)
        XCTAssertEqual(outcome.failedCount, 0)
        XCTAssertEqual(updated.stations[0].name, "My Custom Name") // manual name preserved
        XCTAssertEqual(updated.stations[0].getStreamUri(), "http://new.example.com/stream")
        XCTAssertEqual(updated.stations[0].codec, "AAC")
        XCTAssertEqual(updated.stations[0].bitrate, 256)
        XCTAssertEqual(updated.stations[0].remoteImageLocation, "https://new.example.com/fav.png")
    }

    func testProbeSendsExactRangeHeaderAndPreservesRedirectFinalURL() async throws {
        var sawRangeHeader: String?
        MockURLProtocol.requestHandler = { request in
            if request.url!.path == "/direct-redirect" {
                sawRangeHeader = request.value(forHTTPHeaderField: "Range")
                let headers = ["Location": "/resolved-stream.mp3"]
                let resp = HTTPURLResponse(url: request.url!, statusCode: 302, httpVersion: nil, headerFields: headers)!
                return (resp, Data())
            }
            let headers = ["Content-Type": "audio/mpeg", "icy-name": "Redirected FM"]
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: headers)!
            return (resp, Data())
        }

        let probe = StreamProbeService(session: mockSession)
        let stations = try await StationURLFactory.createStations(
            from: "https://radio.example.com/direct-redirect",
            probeService: probe,
            allowLocalNetwork: true
        )
        XCTAssertEqual(sawRangeHeader, "bytes=0-4095")
        XCTAssertEqual(stations.count, 1)
        XCTAssertEqual(stations[0].getStreamUri(), "https://radio.example.com/resolved-stream.mp3")
        XCTAssertEqual(stations[0].remoteStationLocation, "https://radio.example.com/direct-redirect")
    }

    func testStationUpdaterRateLimitGuardAndForceOverride() async {
        var currentTime = Date(timeIntervalSince1970: 1_700_000_000)
        let prefs = InMemoryPreferencesStore()
        let service = RadioBrowserService(session: mockSession, preferences: prefs, mirrors: ["de1.api.radio-browser.info"])
        MockURLProtocol.requestHandler = { request in
            let json = """
            [{"changeuuid":"c3","stationuuid":"rb-1","name":"Fresh FM","url":"http://fresh.example.com/s","url_resolved":"http://fresh.example.com/s","homepage":"","favicon":"","codec":"MP3","bitrate":128}]
            """
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(json.utf8))
        }

        let station = Station(uuid: "b1", name: "Old FM", streamUris: ["http://old.example.com/s"], streamContent: "audio/mpeg", radioBrowserStationUuid: "rb-1")
        let collection = Collection(stations: [station])

        let updater = StationUpdater(
            radioBrowser: service,
            probeService: StreamProbeService(session: mockSession),
            preferences: prefs,
            nowProvider: { currentTime }
        )

        // First update succeeds
        let (_, first) = await updater.updateCollection(collection)
        XCTAssertFalse(first.rateLimited)
        XCTAssertEqual(first.updatedCount, 1)

        // Second update 30s later is rate-limited (min 180s)
        currentTime = currentTime.addingTimeInterval(30)
        let (_, second) = await updater.updateCollection(collection)
        XCTAssertTrue(second.rateLimited)
        XCTAssertEqual(second.updatedCount, 0)

        // Force override bypasses rate limit
        let (_, forced) = await updater.updateCollection(collection, force: true)
        XCTAssertFalse(forced.rateLimited)
        XCTAssertEqual(forced.updatedCount, 1)

        // After 180s elapsed, update is allowed again
        currentTime = currentTime.addingTimeInterval(180)
        let (_, third) = await updater.updateCollection(collection)
        XCTAssertFalse(third.rateLimited)
        XCTAssertEqual(third.updatedCount, 1)
    }

    func testPlaylistParsersFilterUnsupportedEntriesWithContentTypeDetector() {
        let m3u = """
        #EXTM3U
        #EXTINF:-1,Good MP3
        http://good.example.com/stream.mp3
        #EXTINF:-1,HTML Page
        http://html.example.com/index.html
        #EXTINF:-1,Good AAC
        http://good.example.com/stream.aac
        """
        let m3uStations = M3UParser.parseStations(text: m3u) { uri in
            if uri.contains(".mp3") { return "audio/mpeg" }
            if uri.contains(".aac") { return "audio/aac" }
            return "text/html"
        }
        XCTAssertEqual(m3uStations.count, 2)
        XCTAssertEqual(m3uStations.map { $0.name }, ["Good MP3", "Good AAC"])
        XCTAssertEqual(m3uStations[0].streamContent, "audio/mpeg")

        let pls = """
        [playlist]
        File1=http://good.example.com/stream.mp3
        Title1=Good PLS
        File2=http://bad.example.com/page
        Title2=Bad PLS
        """
        let plsStations = PLSParser.parseStations(text: pls) { uri in
            uri.contains(".mp3") ? "audio/mpeg" : "text/html"
        }
        XCTAssertEqual(plsStations.count, 1)
        XCTAssertEqual(plsStations[0].name, "Good PLS")
    }
}
