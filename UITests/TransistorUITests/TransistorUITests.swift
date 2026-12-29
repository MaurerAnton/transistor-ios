// SPDX-License-Identifier: AGPL-3.0-only
//
//  TransistorUITests.swift
//  TransistorUITests
//
//  End-to-end XCUITest user journeys for Transistor iOS.
//

import XCTest

final class TransistorUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launchCleanApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--uitest", "--reset-state", "--seed-sample"]
        app.launch()
        return app
    }

    private func scrollToElement(_ element: XCUIElement, in app: XCUIApplication, maxSwipes: Int = 6) {
        var attempts = 0
        while (!element.exists || !element.isHittable) && attempts < maxSwipes {
            app.swipeUp()
            attempts += 1
        }
    }

    func testSeededStationsDisplayedAndOnboardingHidden() {
        let app = launchCleanApp()
        XCTAssertTrue(app.staticTexts["station_name_Byte FM"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["station_name_Radio Paradise"].exists)
        XCTAssertFalse(app.staticTexts["Get started"].exists)
    }

    func testAddManualStationStarAndDeleteUndo() {
        let app = launchCleanApp()
        XCTAssertTrue(app.staticTexts["station_name_Byte FM"].waitForExistence(timeout: 10))

        // Open Add Station sheet
        app.buttons["add_station_button"].tap()
        XCTAssertTrue(app.textFields["add_station_manual_name_field"].waitForExistence(timeout: 5))

        app.textFields["add_station_manual_name_field"].tap()
        app.textFields["add_station_manual_name_field"].typeText("Test Stream FM")

        app.textFields["add_station_manual_url_field"].tap()
        app.textFields["add_station_manual_url_field"].typeText("http://test.example.com/stream")

        let submit = app.buttons["add_station_submit_button"]
        scrollToElement(submit, in: app)
        submit.tap()

        // Verify station appears in the list
        let stationLabel = app.staticTexts["station_name_Test Stream FM"]
        XCTAssertTrue(stationLabel.waitForExistence(timeout: 8))

        // Star the station
        let starButton = app.buttons["station_star_button_Test Stream FM"]
        scrollToElement(starButton, in: app)
        starButton.tap()
        XCTAssertTrue(app.images["station_star_icon_Test Stream FM"].waitForExistence(timeout: 5))

        // Delete via swipe left and Undo banner
        stationLabel.swipeLeft()
        let undoButton = app.buttons["undo_delete_button"]
        if !undoButton.waitForExistence(timeout: 3) {
            let deleteBtn = app.buttons["station_swipe_delete_Test Stream FM"]
            if deleteBtn.waitForExistence(timeout: 2) {
                deleteBtn.tap()
            }
        }
        XCTAssertTrue(undoButton.waitForExistence(timeout: 5))
        undoButton.tap()
        XCTAssertTrue(app.staticTexts["station_name_Test Stream FM"].waitForExistence(timeout: 5))
    }

    func testEditStationNameViaEditStationSheet() {
        let app = launchCleanApp()
        XCTAssertTrue(app.staticTexts["station_name_Byte FM"].waitForExistence(timeout: 10))

        // Enable Edit Stations in Settings
        app.buttons["open_settings_button"].tap()
        let editStationsToggle = app.switches["settings_edit_stations_toggle"]
        scrollToElement(editStationsToggle, in: app)
        XCTAssertTrue(editStationsToggle.waitForExistence(timeout: 5))
        editStationsToggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        app.buttons["settings_done_button"].tap()

        // Open Edit sheet for Byte FM
        let editButton = app.buttons["station_edit_menu_Byte FM"]
        XCTAssertTrue(editButton.waitForExistence(timeout: 5))
        editButton.tap()

        let nameField = app.textFields["edit_station_name_field"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        let clearButton = app.buttons["edit_station_clear_name_button"]
        if clearButton.waitForExistence(timeout: 2) {
            clearButton.tap()
        }
        nameField.tap()
        nameField.typeText("Byte FM Renamed")

        app.buttons["edit_station_save_button"].tap()

        XCTAssertTrue(app.staticTexts["station_name_Byte FM Renamed"].waitForExistence(timeout: 8))
    }

    func testPlayerExpansionSleepTimerAndSettingsAbout() {
        let app = launchCleanApp()
        XCTAssertTrue(app.staticTexts["station_name_Byte FM"].waitForExistence(timeout: 10))

        // Start playback on Byte FM
        let playButton = app.buttons["station_play_button_Byte FM"]
        XCTAssertTrue(playButton.waitForExistence(timeout: 5))
        playButton.tap()

        // Wait for player card play/pause button to become available
        let expandButton = app.buttons["player_expand_button"]
        XCTAssertTrue(expandButton.waitForExistence(timeout: 8))
        expandButton.tap()

        // Start Sleep Timer
        let sleepStart = app.buttons["player_sleep_timer_start_button"]
        XCTAssertTrue(sleepStart.waitForExistence(timeout: 5))
        sleepStart.tap()

        // Verify countdown appears
        let remaining = app.staticTexts["player_sleep_timer_remaining"]
        XCTAssertTrue(remaining.waitForExistence(timeout: 5))
        XCTAssertTrue(remaining.label.contains("1") || remaining.label.contains("15"))

        // Cancel Sleep Timer
        let sleepCancel = app.buttons["player_sleep_timer_cancel_button"]
        XCTAssertTrue(sleepCancel.waitForExistence(timeout: 5))
        sleepCancel.tap()
        XCTAssertTrue(app.staticTexts["player_sleep_timer_off"].waitForExistence(timeout: 5))

        // Open Settings and navigate to About
        app.buttons["open_settings_button"].tap()
        let aboutButton = app.buttons["settings_about_button"]
        scrollToElement(aboutButton, in: app)
        XCTAssertTrue(aboutButton.waitForExistence(timeout: 5))
        aboutButton.tap()

        XCTAssertTrue(app.staticTexts["about_version_label"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["about_license_text"].exists)
    }

    func testSilentSimulatedPlayerAndShortcutURLCopy() {
        let app = launchCleanApp()
        XCTAssertTrue(app.staticTexts["station_name_Byte FM"].waitForExistence(timeout: 10))

        // Start playback via SilentSimulatedPlayer (immediate transition to .playing)
        let playButton = app.buttons["station_play_button_Byte FM"]
        XCTAssertTrue(playButton.waitForExistence(timeout: 5))
        playButton.tap()
        XCTAssertTrue(app.buttons["player_expand_button"].waitForExistence(timeout: 8))
        app.buttons["player_expand_button"].tap()
        XCTAssertTrue(app.staticTexts["player_station_name"].waitForExistence(timeout: 5))

        // Collapse player, enable Edit Stations, and verify Copy Shortcut URL action
        app.buttons["player_collapse_button"].tap()
        app.buttons["open_settings_button"].tap()
        let editStationsToggle = app.switches["settings_edit_stations_toggle"]
        scrollToElement(editStationsToggle, in: app)
        editStationsToggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        app.buttons["settings_done_button"].tap()

        let editButton = app.buttons["station_edit_menu_Byte FM"]
        XCTAssertTrue(editButton.waitForExistence(timeout: 5))
        editButton.tap()
        let copyShortcut = app.buttons["edit_station_copy_shortcut_button"]
        scrollToElement(copyShortcut, in: app)
        XCTAssertTrue(copyShortcut.waitForExistence(timeout: 5))
        copyShortcut.tap()
        XCTAssertTrue(app.staticTexts["toast_banner"].waitForExistence(timeout: 5))
    }
}
