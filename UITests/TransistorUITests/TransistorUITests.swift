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
        XCTAssertTrue(submit.waitForExistence(timeout: 5))
        submit.tap()

        // Verify station appears in the list
        let stationLabel = app.staticTexts["station_name_Test Stream FM"]
        XCTAssertTrue(stationLabel.waitForExistence(timeout: 8))

        // Star the station
        let starButton = app.buttons["station_star_button_Test Stream FM"]
        XCTAssertTrue(starButton.waitForExistence(timeout: 5))
        starButton.tap()
        XCTAssertTrue(app.images["station_star_icon_Test Stream FM"].waitForExistence(timeout: 5))

        // Delete via swipe left and Undo
        stationLabel.swipeLeft()
        let deleteButton = app.buttons["station_swipe_delete_Test Stream FM"]
        if deleteButton.waitForExistence(timeout: 2) {
            deleteButton.tap()
        }
        let undoButton = app.buttons["undo_delete_button"]
        if undoButton.waitForExistence(timeout: 5) {
            undoButton.tap()
            XCTAssertTrue(stationLabel.waitForExistence(timeout: 5))
        }
    }

    func testEditStationNameViaEditStationSheet() {
        let app = launchCleanApp()
        XCTAssertTrue(app.staticTexts["station_name_Byte FM"].waitForExistence(timeout: 10))

        // Enable Edit Stations in Settings
        app.buttons["open_settings_button"].tap()
        let editStationsToggle = app.switches["settings_edit_stations_toggle"]
        XCTAssertTrue(editStationsToggle.waitForExistence(timeout: 5))
        editStationsToggle.tap()
        app.buttons["settings_done_button"].tap()

        // Open Edit sheet for Byte FM
        let editButton = app.buttons["station_edit_menu_Byte FM"]
        XCTAssertTrue(editButton.waitForExistence(timeout: 5))
        editButton.tap()

        let nameField = app.textFields["edit_station_name_field"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.tap()
        // Clear existing text then type new name
        nameField.press(forDuration: 1.0)
        if app.menuItems["Select All"].waitForExistence(timeout: 3) {
            app.menuItems["Select All"].tap()
            nameField.typeText("Byte FM Renamed")
        } else {
            let deleteString = String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12)
            nameField.typeText(deleteString + "Byte FM Renamed")
        }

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
        XCTAssertTrue(aboutButton.waitForExistence(timeout: 5))
        // Scroll to About if needed
        if !aboutButton.isHittable {
            app.swipeUp()
        }
        aboutButton.tap()

        XCTAssertTrue(app.staticTexts["about_version_label"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["about_license_text"].exists)
    }
}
