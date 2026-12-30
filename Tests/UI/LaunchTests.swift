import XCTest

final class LaunchTests: XCTestCase {
    @MainActor private func capture(_ window: XCUIElement, name: String) {
        let image = XCTAttachment(data: window.screenshot().pngRepresentation, uniformTypeIdentifier: "public.png")
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    @MainActor func testLaunchDefaultsToSimulation() {
        let app = XCUIApplication()
        app.launchArguments = ["-brewEnabled", "NO", "-days", "0", "-dailyAppUpdates", "NO", "-AppleLanguages", "(en)"]
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20))
        let settings = app.descendants(matching: .any)["settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        let active = NSPredicate(format: "enabled == true")
        let loaded = XCTNSPredicateExpectation(predicate: active, object: settings)
        XCTAssertEqual(XCTWaiter.wait(for: [loaded], timeout: 60), .completed)
        let search = app.descendants(matching: .any)["appSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        let list = app.descendants(matching: .any)["applicationList"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        let window = app.windows.firstMatch
        XCTAssertGreaterThan(list.frame.height, window.frame.height * 0.55, "The list should fill the window")
        capture(window, name: "Applications")
        app.descendants(matching: .any)["macUpdates"].click()
        XCTAssertTrue(app.buttons["checkMacUpdates"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["enableHomebrew"].exists)
        capture(window, name: "MacUpdates")
        app.descendants(matching: .any)["updates"].click()
        XCTAssertFalse(app.buttons["checkMacUpdates"].exists)
        XCTAssertFalse(app.buttons["upgradeAll"].exists, "Homebrew was not authorized")
        capture(window, name: "HomebrewUpdates")
        settings.click()
        let change = app.descendants(matching: .any)["live"]
        XCTAssertTrue(change.waitForExistence(timeout: 5))
        let value = change.value
        let state = (value as? NSNumber)?.stringValue ?? (value as? String)
        XCTAssertEqual(state, "0", "Expected changes to be off: \(change.debugDescription)")
        let updates = app.buttons["checkAppUpdates"]
        XCTAssertTrue(updates.waitForExistence(timeout: 5))
        XCTAssertFalse(app.secureTextFields.firstMatch.exists)
        if updates.isEnabled {
            XCTAssertTrue(app.descendants(matching: .any)["dailyAppUpdates"].exists)
        }
        capture(window, name: "Settings")
        app.descendants(matching: .any)["permissions"].click()
        XCTAssertTrue(app.buttons["openAppManagement"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["restartApp"].exists)
        XCTAssertFalse(app.secureTextFields.firstMatch.exists)
        capture(window, name: "Permissions")
        app.buttons["reviewAfterPermissions"].click()
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["confirmOperation"].exists)
    }
}
