import XCTest

final class LaunchTests: XCTestCase {
    @MainActor func testLaunchDefaultsToSimulation() {
        let app = XCUIApplication()
        app.launchArguments = ["-brewEnabled", "NO", "-days", "0", "-AppleLanguages", "(en)"]
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20))
        let settings = app.descendants(matching: .any)["settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        let active = NSPredicate(format: "enabled == true")
        let loaded = XCTNSPredicateExpectation(predicate: active, object: settings)
        XCTAssertEqual(XCTWaiter.wait(for: [loaded], timeout: 60), .completed)
        settings.click()
        let change = app.descendants(matching: .any)["live"]
        XCTAssertTrue(change.waitForExistence(timeout: 5))
        XCTAssertEqual(change.value as? String, "0")
    }
}
