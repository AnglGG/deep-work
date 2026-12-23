import XCTest

/// Pulling «Apuntar» down never loses what is written: it asks, or it is there the next time.
final class CaptureTests: XCTestCase {
    private let app = XCUIApplication(), patience: TimeInterval = 20

    func testPulledDownNothingWrittenIsLost() {
        continueAfterFailure = false
        app.launchArguments = ["-datos", "ejemplo", "-ahora", "2026-12-21T11:42:00", "-sinPermisos", "YES"]; app.launch()
        // Right after installing, the system may have opened it by itself, without these arguments.
        if !app.staticTexts["Lunes 21"].firstMatch.waitForExistence(timeout: 5) { app.terminate(); app.launch() }
        let field = app.descendants(matching: .any)["campo"].firstMatch, open = app.tabBars.buttons["Apuntar"].firstMatch, discard = app.buttons["Descartar"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: patience)); open.tap()
        XCTAssertTrue(field.waitForExistence(timeout: patience)); XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: patience))
        field.typeText("Idea a medias"); XCTAssertEqual(field.value as? String, "Idea a medias")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        let asks = discard.waitForExistence(timeout: 3)
        XCTContext.runActivity(named: "Al bajarla: " + (asks ? "pregunta" : "se cierra")) { _ in }
        if asks {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap(); XCTAssertTrue(discard.waitForNonExistence(timeout: patience))
        } else { XCTAssertTrue(field.waitForNonExistence(timeout: patience), "no se ha bajado"); open.tap(); XCTAssertTrue(field.waitForExistence(timeout: patience)) }
        XCTAssertEqual(field.value as? String, "Idea a medias")
        app.descendants(matching: .any)["cancelar"].firstMatch.tap(); XCTAssertTrue(discard.waitForExistence(timeout: patience)); discard.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: patience))
        open.tap(); XCTAssertTrue(field.waitForExistence(timeout: patience)); XCTAssertEqual(field.value as? String ?? "", "")
    }
}
