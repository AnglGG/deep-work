import XCTest

/// Each change he sees every day, alone, with a still second before and after. Xcode records it and `ios/peliculas.sh` looks at it, frame by frame.
final class FilmTests: XCTestCase {
    private let app = XCUIApplication()
    /// The next film begins with what this one leaves on the screen: not the app, or it would take it for its own.
    override func tearDown() { mark("fin"); app.terminate() }
    /// Where to begin to look and where to stop: outside, iOS brings the app in or takes it away.
    private func mark(_ name: String) { let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); picture.name = name; picture.lifetime = .keepAlways; add(picture) }
    private func launch(_ data: String = "ejemplo") {
        app.launchArguments = ["-datos", data, "-ahora", "2026-12-21T11:42:00", "-sinPermisos", "YES"]
        app.launch(); _ = app.tabBars.firstMatch.waitForExistence(timeout: 20)
        // Right after installing, the system may have opened it by itself, without these arguments.
        if !app.staticTexts["Lunes 21"].firstMatch.waitForExistence(timeout: 3) { app.terminate(); app.launch(); _ = app.tabBars.firstMatch.waitForExistence(timeout: 20) }
        still(1.2)
        mark("listo"); still(0.5)
    }
    private func still(_ seconds: Double = 1.2) { Thread.sleep(forTimeInterval: seconds) }
    /// Whatever it takes to be there: on a busy Mac the first keyboard needed more than the pause after the touch, and the film ended halfway.
    private func find(_ id: String) -> XCUIElement { let e = app.descendants(matching: .any)[id].firstMatch; XCTAssertTrue(e.waitForExistence(timeout: 20), id); return e }
    private func bar(_ name: String) { app.tabBars.buttons[name].firstMatch.tap() }

    func testZAbrir() { launch(); app.terminate(); still(1.5); app.launch(); still(2) }
    func testPestana() { launch(); bar("Tareas"); still(); bar("Día"); still() }
    func testDia() {
        launch(); app.swipeLeft(); still(); app.swipeRight(); still()
        app.buttons.matching(NSPredicate(format: "label CONTAINS '24'")).firstMatch.tap(); still()
    }
    func testFicha() { launch(); bar("Tareas"); still(); find("tarea-c").tap(); still(1.6); find("listo").tap(); still(1.6) }
    func testCaptura() {
        launch(); bar("Apuntar"); still(1.8); let field = find("campo")
        // The field is there before it is ready to be written in: that is when the keyboard comes.
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 20), "teclado")
        field.typeText("Dentista el viernes a las 7"); still(); find("guardar").tap(); still(1.8)
    }
    func testCompletar() { launch(); bar("Tareas"); still(); find("completar-c").tap(); still(2) }
    func testTerminar() { launch(); find("terminar").tap(); still(2) }
}
