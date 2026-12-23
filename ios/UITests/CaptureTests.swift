import XCTest

/// «Apuntar» opens whole, at once, and pulling it down never loses what is written.
final class CaptureTests: XCTestCase {
    private let app = XCUIApplication(), patience: TimeInterval = 20

    func testItOpensWholeAndAsksBeforeLosingWords() {
        continueAfterFailure = false
        app.launchArguments = ["-datos", "ejemplo", "-ahora", "2026-12-21T11:42:00", "-sinPermisos", "YES"]; app.launch()
        let field = app.descendants(matching: .any)["campo"].firstMatch, open = app.tabBars.buttons["Apuntar"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: patience)); open.tap()
        XCTAssertTrue(field.waitForExistence(timeout: patience)); XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: patience))
        // As high as the keyboard ever takes it: half open it began at the middle of the screen.
        XCTAssertLessThan(field.frame.minY, app.frame.height * 0.35)
        field.typeText("Idea a medias")
        func pull() { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95))) }
        pull(); let discard = app.buttons["Descartar"].firstMatch
        XCTAssertTrue(discard.waitForExistence(timeout: patience), "it asks")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap()
        XCTAssertTrue(discard.waitForNonExistence(timeout: patience)); XCTAssertEqual(field.value as? String, "Idea a medias")
        pull(); XCTAssertTrue(discard.waitForExistence(timeout: patience)); discard.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: patience))
    }
}
