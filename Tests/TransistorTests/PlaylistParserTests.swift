// SPDX-License-Identifier: AGPL-3.0-only
//
//  PlaylistParserTests.swift
//  TransistorTests
//
//  Comprehensive tests for M3U/M3U8/PLS parsers, exporters, URL validation,
//  and StationURLFactory.
//

import XCTest
@testable import TransistorCore

final class PlaylistParserTests: XCTestCase {

    // MARK: - M3U Tests

    func testParseStandardExtendedM3U() {
        let m3u = """
        #EXTM3U
        #EXTINF:-1,Byte FM
        http://bytefm.cast.addradio.de/bytefm/main/mid/stream
        #EXTINF:-1,Radio Paradise
        https://stream.radioparadise.com/aac-128
        """
        let entries = M3UParser.parseEntries(text: m3u)
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries[0].title, "Byte FM")
        XCTAssertEqual(entries[0].streamUri, "http://bytefm.cast.addradio.de/bytefm/main/mid/stream")
        XCTAssertEqual(entries[1].title, "Radio Paradise")
        XCTAssertEqual(entries[1].streamUri, "https://stream.radioparadise.com/aac-128")
    }

    func testParseM3UWithUTF8BOMAndCRLF() {
        let m3u = "\u{FEFF}#EXTM3U\r\n#EXTINF:0,Station One\r\nhttp://example.com/stream1\r\n"
        let stations = M3UParser.parseStations(text: m3u)
        XCTAssertEqual(stations.count, 1)
        XCTAssertEqual(stations[0].name, "Station One")
        XCTAssertEqual(stations[0].getStreamUri(), "http://example.com/stream1")
    }

    func testParseM3UWithoutTitleFallsBackToURL() {
        let m3u = """
        #EXTM3U
        http://example.com/raw-stream
        """
        let entries = M3UParser.parseEntries(text: m3u)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].streamUri, "http://example.com/raw-stream")
        XCTAssertEqual(entries[0].title, "http://example.com/raw-stream")
    }

    func testParseM3URelativeURLsResolution() {
        let m3u = """
        #EXTM3U
        #EXTINF:-1,Local Relative
        /channels/jazz.pls
        """
        let base = URL(string: "https://radio.example.org/playlists/all.m3u")!
        let entries = M3UParser.parseEntries(text: m3u, baseURL: base)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].streamUri, "https://radio.example.org/channels/jazz.pls")
        XCTAssertEqual(entries[0].title, "Local Relative")
    }

    func testParseM3UFallbackURIs() {
        let m3u = """
        #EXTM3U
        #EXTINF:-1,Backup Stream
        http://primary.example.com/live
        #EXTFALLBACK:http://backup1.example.com/live
        #EXTFALLBACK:http://backup2.example.com/live
        """
        let entries = M3UParser.parseEntries(text: m3u)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].streamUri, "http://primary.example.com/live")
        XCTAssertEqual(entries[0].fallbackUris, [
            "http://backup1.example.com/live",
            "http://backup2.example.com/live"
        ])
        let stations = M3UParser.parseStations(text: m3u)
        XCTAssertEqual(stations[0].streamUris.count, 3)
    }

    func testParseM3USkipsCommentsAndBlankLines() {
        let m3u = """
        #EXTM3U
        # a plain comment

        #EXTINF:-1,Music Radio
        #EXTVLCOPT:network-caching=1000
        http://music.example.com/live.mp3
        """
        let entries = M3UParser.parseEntries(text: m3u)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].title, "Music Radio")
        XCTAssertEqual(entries[0].streamUri, "http://music.example.com/live.mp3")
    }

    func testExportAndReimportM3URoundTrip() {
        let now = Date(timeIntervalSince1970: 1700000000)
        let s1 = Station(name: "Radio Alpha", streamUris: ["http://alpha.example.com/stream"], streamContent: "audio/mpeg", modificationDate: now)
        let s2 = Station(name: "Radio Beta", streamUris: ["http://beta.example.com/stream"], streamContent: "audio/aac", modificationDate: now)
        let collection = Collection(stations: [s1, s2], modificationDate: now)

        let exported = M3UParser.exportM3U(collection: collection)
        XCTAssertTrue(exported.hasPrefix("#EXTM3U\n"))
        XCTAssertTrue(exported.contains("#EXTINF:-1,Radio Alpha\nhttp://alpha.example.com/stream\n"))
        XCTAssertTrue(exported.contains("#EXTINF:-1,Radio Beta\nhttp://beta.example.com/stream\n"))

        let reparsed = M3UParser.parseStations(text: exported)
        XCTAssertEqual(reparsed.count, 2)
        XCTAssertEqual(reparsed[0].name, "Radio Alpha")
        XCTAssertEqual(reparsed[0].getStreamUri(), "http://alpha.example.com/stream")
        XCTAssertEqual(reparsed[1].name, "Radio Beta")
        XCTAssertEqual(reparsed[1].getStreamUri(), "http://beta.example.com/stream")
    }

    func testExportExtendedM3UIncludesStarredAndMime() {
        let now = Date()
        let s1 = Station(starred: true, name: "Starred FM", streamUris: ["http://star.example.com/live"], streamContent: "audio/ogg", modificationDate: now)
        let collection = Collection(stations: [s1], modificationDate: now)
        let exported = M3UParser.exportExtendedM3UWithMetadata(collection: collection)
        XCTAssertTrue(exported.contains("#EXTGRP:starred"))
        XCTAssertTrue(exported.contains("#EXTMIME:audio/ogg"))
    }

    func testMalformedM3UHandlesGracefully() {
        let weird = """
        #EXTINF:
        #EXTINF:-1,
        #EXTINF:notanumber,
        http://valid-stream.example.com/ok
        #EXTINF:-1,Empty URL Next

        """
        let entries = M3UParser.parseEntries(text: weird)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].streamUri, "http://valid-stream.example.com/ok")
    }

    // MARK: - PLS Tests

    func testParseStandardPLSWithOrderedAndReversedTitles() {
        let pls = """
        [playlist]
        NumberOfEntries=2
        File1=http://one.example.com/stream1
        Title1=Station One
        Length1=-1
        Title2=Station Two
        File2=http://two.example.com/stream2
        Length2=-1
        Version=2
        """
        let entries = PLSParser.parseEntries(text: pls)
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries[0].title, "Station One")
        XCTAssertEqual(entries[0].streamUri, "http://one.example.com/stream1")
        XCTAssertEqual(entries[1].title, "Station Two")
        XCTAssertEqual(entries[1].streamUri, "http://two.example.com/stream2")
    }

    func testParsePLSCaseInsensitiveAndRelativeURL() {
        let pls = """
        [playlist]
        file1=/live/stream.mp3
        title1=Lowercase Keys
        """
        let base = URL(string: "https://pls.example.org/listen.pls")!
        let entries = PLSParser.parseEntries(text: pls, baseURL: base)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].streamUri, "https://pls.example.org/live/stream.mp3")
        XCTAssertEqual(entries[0].title, "Lowercase Keys")
    }

    func testParsePLSWithoutTitleUsesURL() {
        let pls = """
        [playlist]
        File1=http://notitle.example.com/stream
        """
        let entries = PLSParser.parseEntries(text: pls)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].title, "http://notitle.example.com/stream")
    }

    func testExportAndReimportPLSRoundTrip() {
        let now = Date()
        let s1 = Station(name: "Jazz FM", streamUris: ["http://jazz.example.com/stream"], modificationDate: now)
        let s2 = Station(name: "Classical FM", streamUris: ["http://classical.example.com/stream"], modificationDate: now)
        let collection = Collection(stations: [s1, s2], modificationDate: now)

        let exported = PLSParser.exportPLS(collection: collection)
        XCTAssertTrue(exported.contains("[playlist]"))
        XCTAssertTrue(exported.contains("NumberOfEntries=2"))
        XCTAssertTrue(exported.contains("File1=http://jazz.example.com/stream"))
        XCTAssertTrue(exported.contains("Title2=Classical FM"))

        let reparsed = PLSParser.parseStations(text: exported)
        XCTAssertEqual(reparsed.count, 2)
        XCTAssertEqual(reparsed[0].name, "Jazz FM")
        XCTAssertEqual(reparsed[1].getStreamUri(), "http://classical.example.com/stream")
    }

    // MARK: - URL Validator & MIME Tests

    func testURLValidation() {
        XCTAssertTrue(StreamURLValidator.isValidURL("http://example.com/stream"))
        XCTAssertTrue(StreamURLValidator.isValidURL("https://example.com:8443/live.mp3"))
        XCTAssertFalse(StreamURLValidator.isValidURL(""))
        XCTAssertFalse(StreamURLValidator.isValidURL("ftp://example.com/a"))
        XCTAssertFalse(StreamURLValidator.isValidURL("not a url"))
        XCTAssertFalse(StreamURLValidator.isValidURL("http://"))
    }

    func testLocalNetworkDetection() {
        XCTAssertTrue(StreamURLValidator.isLocalNetworkURL("http://localhost:8000/stream"))
        XCTAssertTrue(StreamURLValidator.isLocalNetworkURL("http://127.0.0.1:8080/radio"))
        XCTAssertTrue(StreamURLValidator.isLocalNetworkURL("http://192.168.1.50:8000/live"))
        XCTAssertTrue(StreamURLValidator.isLocalNetworkURL("http://10.0.0.5/stream"))
        XCTAssertTrue(StreamURLValidator.isLocalNetworkURL("http://172.16.0.2:8000/stream"))
        XCTAssertTrue(StreamURLValidator.isLocalNetworkURL("http://myserver.local/stream"))
        XCTAssertFalse(StreamURLValidator.isLocalNetworkURL("http://example.com/live"))
        XCTAssertFalse(StreamURLValidator.isLocalNetworkURL("http://172.32.0.1/stream"))
    }

    func testContentTypeHeaderParsingAndNormalization() {
        let parsed = StreamURLValidator.parseContentTypeHeader("Audio/MPEG; charset=UTF-8")
        XCTAssertEqual(parsed.type, "audio/mpeg")
        XCTAssertEqual(parsed.charset, "UTF-8")

        // HLS mislabelled as M3U
        let hlsNormalized = StreamURLValidator.normalizeStreamContentType(
            headerType: "audio/x-mpegurl",
            bodyLines: ["#EXTM3U", "#EXT-X-VERSION:3", "#EXT-X-TARGETDURATION:10"]
        )
        XCTAssertEqual(hlsNormalized, TransistorKeys.mimeTypeHls)

        // Octet stream resolved via Content-Disposition
        let octetNormalized = StreamURLValidator.normalizeStreamContentType(
            headerType: "application/octet-stream",
            contentDisposition: "attachment; filename=\"station.m3u\""
        )
        XCTAssertEqual(octetNormalized, TransistorKeys.mimeTypeM3U)
    }

    func testCreateStationsFromLocalPlaylistM3UAndPLS() {
        let m3u = "#EXTM3U\n#EXTINF:-1,My Stream\nhttp://example.com/a\n"
        let m3uStations = StationURLFactory.createStationsFromLocalPlaylist(content: m3u, fileName: "my.m3u")
        XCTAssertEqual(m3uStations.count, 1)
        XCTAssertEqual(m3uStations[0].name, "My Stream")

        let pls = "[playlist]\nFile1=http://example.com/b\n"
        let plsStations = StationURLFactory.createStationsFromLocalPlaylist(content: pls, fileName: "fallback.pls")
        XCTAssertEqual(plsStations.count, 1)
        XCTAssertEqual(plsStations[0].name, "fallback")
    }
}
