// SPDX-License-Identifier: AGPL-3.0-only
//
//  SleepTimerAndICYTests.swift
//  TransistorTests
//
//  Tests for SleepTimer countdown/extend/pause/resume/cancel/expire and
//  ICY StreamTitle parsing + MetadataHistoryStore.
//

import XCTest
@testable import TransistorCore

final class FakeSleepTimerClock: SleepTimerClock {
    var now: Date = Date(timeIntervalSince1970: 1_700_000_000)
    var scheduledHandler: (() -> Void)?
    var scheduleCount: Int = 0

    func schedule(every interval: TimeInterval, _ handler: @escaping () -> Void) {
        scheduleCount += 1
        scheduledHandler = handler
    }

    func invalidate() {
        scheduledHandler = nil
    }

    func advance(by seconds: TimeInterval) {
        now = now.addingTimeInterval(seconds)
        scheduledHandler?()
    }
}

final class SleepTimerAndICYTests: XCTestCase {

    // MARK: - Sleep Timer

    func testSleepTimerStartTickExtendAndExpire() {
        let prefs = InMemoryPreferencesStore()
        let clock = FakeSleepTimerClock()
        let timer = SleepTimer(preferences: prefs, clock: clock)

        var expired = false
        var lastRemaining: TimeInterval = -1
        timer.onExpire = { expired = true }
        timer.onTick = { rem, _ in lastRemaining = rem }

        XCTAssertFalse(timer.isRunning)
        XCTAssertEqual(timer.remainingTime, 0)

        timer.start()
        XCTAssertTrue(timer.isRunning)
        XCTAssertTrue(prefs.loadSleepTimerRunning())
        XCTAssertEqual(timer.remainingTime, 900, accuracy: 0.01)
        XCTAssertEqual(timer.formattedRemainingTime, "15:00")

        // Advance 5 minutes -> 10 minutes left
        clock.advance(by: 300)
        XCTAssertEqual(timer.remainingTime, 600, accuracy: 0.01)
        XCTAssertEqual(lastRemaining, 600, accuracy: 0.01)
        XCTAssertFalse(expired)

        // Extend by another 15 minutes -> 25 minutes left
        timer.start()
        XCTAssertEqual(timer.remainingTime, 1500, accuracy: 0.01)
        XCTAssertEqual(timer.formattedRemainingTime, "25:00")

        // Advance 26 minutes -> expires
        clock.advance(by: 1560)
        XCTAssertTrue(expired)
        XCTAssertFalse(timer.isRunning)
        XCTAssertFalse(prefs.loadSleepTimerRunning())
        XCTAssertEqual(timer.remainingTime, 0)
    }

    func testSleepTimerPauseResumeAndCancel() {
        let prefs = InMemoryPreferencesStore()
        let clock = FakeSleepTimerClock()
        let timer = SleepTimer(preferences: prefs, clock: clock)

        timer.start(extendingBy: 600)
        clock.advance(by: 100)
        XCTAssertEqual(timer.remainingTime, 500, accuracy: 0.01)

        timer.pause()
        // Advancing clock while paused should keep remaining at 500
        clock.advance(by: 3600)
        XCTAssertEqual(timer.remainingTime, 500, accuracy: 0.01)
        XCTAssertTrue(timer.isRunning)

        timer.resumeIfNeeded()
        clock.advance(by: 200)
        XCTAssertEqual(timer.remainingTime, 300, accuracy: 0.01)

        timer.cancel()
        XCTAssertFalse(timer.isRunning)
        XCTAssertEqual(timer.remainingTime, 0)
        XCTAssertFalse(prefs.loadSleepTimerRunning())
    }

    // MARK: - ICY Metadata Parser

    func testICYStreamTitleSingleAndDoubleQuotes() {
        XCTAssertEqual(
            ICYMetadataParser.parseStreamTitle(from: "StreamTitle='David Bowie - The Man Who Sold The World';StreamUrl='';"),
            "David Bowie - The Man Who Sold The World"
        )
        XCTAssertEqual(
            ICYMetadataParser.parseStreamTitle(from: "StreamTitle=\"Miles Davis - So What\";"),
            "Miles Davis - So What"
        )
        XCTAssertEqual(
            ICYMetadataParser.parseStreamTitle(from: "StreamTitle='Don\\'t Stop Believin\\'';"),
            "Don't Stop Believin'"
        )
        XCTAssertNil(ICYMetadataParser.parseStreamTitle(from: "StreamTitle='';"))
        XCTAssertNil(ICYMetadataParser.parseStreamTitle(from: "No metadata here"))
    }

    func testICYDecodesHTMLEntitiesAndTruncates() {
        let html = "Simon &amp; Garfunkel &quot;The Boxer&quot; &#39;Live&#39;"
        let decoded = ICYMetadataParser.sanitizeMetadata(html)
        XCTAssertEqual(decoded, "Simon & Garfunkel \"The Boxer\" 'Live'")

        let longTitle = String(repeating: "A", count: 250)
        let sanitized = ICYMetadataParser.sanitizeMetadata(longTitle)
        XCTAssertEqual(sanitized.count, TransistorKeys.defaultMaxLengthOfMetadataEntry)
    }

    func testTimedMetadataUserInfoExtraction() {
        let userInfo: [AnyHashable: Any] = [
            "ICY-Metadata": "StreamTitle='Boards of Canada - Roygbiv';",
            "title": "Station Title"
        ]
        let parsed = ICYMetadataParser.parseTimedMetadataUserInfo(userInfo)
        XCTAssertTrue(parsed.contains("Boards of Canada - Roygbiv"))
        XCTAssertTrue(parsed.contains("Station Title"))
    }

    // MARK: - Metadata History Store

    func testMetadataHistoryDeduplicationCapAndNavigation() {
        let prefs = InMemoryPreferencesStore()
        let store = MetadataHistoryStore(preferences: prefs, maxEntries: 3)

        XCTAssertNil(store.currentEntry)
        store.record("Track 1")
        store.record("Track 2")
        store.record("Track 3")
        XCTAssertEqual(store.allEntries, ["Track 1", "Track 2", "Track 3"])
        XCTAssertEqual(store.currentEntry, "Track 3")

        // Duplicate record re-appends to end without duplicating
        store.record("Track 1")
        XCTAssertEqual(store.allEntries, ["Track 2", "Track 3", "Track 1"])
        XCTAssertEqual(store.currentEntry, "Track 1")

        // Adding 4th distinct entry evicts oldest
        store.record("Track 4")
        XCTAssertEqual(store.allEntries, ["Track 3", "Track 1", "Track 4"])

        // Navigation wrap-around
        XCTAssertEqual(store.next(), "Track 3")
        XCTAssertEqual(store.previous(), "Track 4")
        XCTAssertEqual(store.previous(), "Track 1")

        // Persisted to preferences
        XCTAssertEqual(prefs.loadMetadataHistory(), ["Track 3", "Track 1", "Track 4"])
        XCTAssertTrue(store.formattedClipboardText().contains("Track 4\n"))
    }
}
