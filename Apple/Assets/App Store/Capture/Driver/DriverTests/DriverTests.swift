import XCTest

final class DriverTests: XCTestCase {
    @MainActor
    func testStagedScreen() throws {
        let environment = ProcessInfo.processInfo.environment
        let expected = environment["SCREENSHOT_EXPECTED"] ?? ""
        try XCTSkipUnless(!expected.isEmpty)
        let application = XCUIApplication(bundleIdentifier: "com.tsubuzaki.AtelierScreenshots.Reader")
        XCTAssertTrue(application.wait(for: .runningForeground, timeout: 10))
        let matches = NSPredicate(format: "label CONTAINS %@ OR identifier == %@", expected, expected)
        let element = application.descendants(matching: .any).matching(matches).firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 10), "Missing \(expected)")
    }
}
