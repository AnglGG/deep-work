import XCTest

/// Writing down without deciding anything: there is nothing to press, and nothing is lost whatever happens to the app.
final class CaptureTests: XCTestCase {
    private let app = XCUIApplication(), patience: TimeInterval = 20
    override func setUp() { continueAfterFailure = false }
    private func find(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func tab(_ name: String) { let b = app.tabBars.buttons[name].firstMatch; XCTAssertTrue(b.appears(within: patience), name); b.tap() }
    private func there(_ title: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", title, title + ", ")).firstMatch }
    /// In the list, however far down: it is lazy, and what is not near is not there.
    private func listed(_ row: XCUIElement) -> Bool {
        _ = row.appears(within: 3); for _ in 0..<8 where !row.exists { app.swipeUp(velocity: .slow); _ = row.appears(within: 1) }
        return row.exists
    }
    private func picture(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }
    private let same = ["-ahora", "2026-12-21T11:42:00", "-sinPermisos", "YES", "-mas-tarde", "YES"]
    private func launch() {
        app.launchArguments = ["-datos", "ejemplo"] + same; app.launch()
        // Right after installing, the system may have opened it by itself, without these arguments.
        if !app.staticTexts["Lunes 21"].firstMatch.waitForExistence(timeout: 5) { app.terminate(); app.launch() }
    }
    private func open() { tab("Apuntar"); XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: patience)); XCTAssertEqual(find("campo").value as? String ?? "", "", "always blank") }

    /// Killed in the middle of a word, with no network (the simulator has none of it): what was written is in the list, and nothing had to be pressed.
    func testKilledInTheMiddleOfAWord() {
        launch(); open(); find("campo").typeText("Comprar bombillas\nLlamar al fonta"); app.terminate()
        app.launchArguments = same; app.launch(); tab("Tareas")
        XCTAssertTrue(listed(there("Comprar bombillas"))); XCTAssertTrue(listed(there("Llamar al fonta"))); picture("tras-morir")
        app.terminate(); app.launch(); tab("Tareas"); XCTAssertTrue(listed(there("Llamar al fonta")))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Llamar al fonta'")).count, 1, "once, however many times it is opened")
    }
    /// Pulled down, it is saved: each line goes up in its shape, several in a sentence are several, and they can be changed or taken back.
    func testPulledDownItIsSaved() {
        launch(); open(); let field = find("campo"); picture("apuntar-1-vacia")
        field.typeText("Llamar a Marta mañana a las 10"); XCTAssertTrue(find("destino").soon(patience) { self.find("destino").label.contains("Mañana a las 10:00") }); picture("apuntar-2-hora")
        field.typeText("\n"); XCTAssertTrue(find("apuntado-Llamar a Marta").appears(within: patience)); XCTAssertEqual(field.value as? String ?? "", ""); Thread.sleep(forTimeInterval: 0.8); picture("apuntar-3-bloque")
        field.typeText("Enviar la factura el lunes\nCena con Luis el sábado a las 21\nComprar pan y pagar la luz\n"); XCTAssertTrue(find("apuntado-Pagar la luz").appears(within: patience)); picture("apuntar-4-varias")
        // Rubbed out from an empty line, the last one comes back to be written on.
        field.typeText(XCUIKeyboardKey.delete.rawValue); XCTAssertTrue(field.soon(patience) { (field.value as? String)?.contains("luz") == true }); field.typeText(" y el gas\n")
        XCTAssertTrue(find("apuntado-Pagar la luz y el gas").appears(within: patience)); picture("apuntar-5-corregida")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        XCTAssertTrue(app.staticTexts["5 cosas apuntadas"].firstMatch.appears(within: patience)); picture("apuntadas")
        open(); let bread = find("apuntado-Comprar pan"); XCTAssertTrue(bread.appears(within: patience), "what was just written is in sight"); picture("recien-apuntado")
        bread.tap(); app.buttons["Quitar"].firstMatch.tap(); XCTAssertTrue(bread.leaves(within: patience)); field.typeText("\n")
        tab("Tareas"); XCTAssertTrue(listed(there("Pagar la luz y el gas"))); XCTAssertFalse(there("Comprar pan").exists)
    }
    /// The ways out. While there is a line, the X leaves it out and the tick writes it down; with it finished, only the tick. «Deshacer» takes away the
    /// last one, and who had moved for it returns.
    func testTheWaysOut() {
        launch(); open(); let field = find("campo"), leave = find("cerrar"), done = find("apuntar-cerrar"), undo = find("deshacer-apuntado")
        XCTAssertTrue(leave.isHittable); XCTAssertEqual(leave.label, "Cerrar"); XCTAssertFalse(done.exists); XCTAssertFalse(undo.exists)
        field.typeText("Dentista a las 17"); XCTAssertTrue(find("destino").soon(patience) { self.find("destino").label.contains("Llamar al gestor pasa a las 18:00") })
        XCTAssertTrue(done.appears(within: patience)); XCTAssertTrue(done.isHittable); XCTAssertEqual(done.label, "Apuntar y cerrar"); XCTAssertEqual(leave.label, "Cerrar sin apuntarlo"); XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'guardado'")).firstMatch.exists); picture("apuntar-mueve")
        field.typeText("\n"); XCTAssertTrue(undo.appears(within: patience)); XCTAssertTrue(leave.leaves(within: patience), "nothing to leave out"); XCTAssertTrue(done.isHittable); Thread.sleep(forTimeInterval: 0.8); picture("apuntar-deshacer"); undo.tap()
        XCTAssertTrue(find("apuntado-Dentista").leaves(within: patience)); XCTAssertTrue(done.leaves(within: patience)); XCTAssertTrue(leave.appears(within: patience))
        field.typeText("Pan y pilas"); leave.tap(); XCTAssertTrue(app.staticTexts["Sin apuntar"].firstMatch.appears(within: patience)); picture("sin-apuntar")
        let gestor = find("bloque-gestor"); XCTAssertTrue(gestor.appears(within: patience)); XCTAssertTrue(gestor.label.contains("17:30"), "back at its hour")
        find("deshacer").tap(); tab("Tareas"); XCTAssertTrue(listed(there("Pan y pilas")), "for a finger that slipped")
        tab("Día"); open(); field.typeText("Agua"); done.tap(); XCTAssertTrue(field.leaves(within: patience)); tab("Tareas"); XCTAssertTrue(listed(there("Agua")), "the tick writes it down")
    }
    /// Another app for a moment, to look something up: it is saved already, and one goes on writing where one was.
    func testLeavingForAMoment() {
        launch(); open(); find("campo").typeText("Pedir cita"); XCUIDevice.shared.press(.home); Thread.sleep(forTimeInterval: 1); app.activate()
        XCTAssertTrue(find("campo").appears(within: patience)); XCTAssertEqual(find("campo").value as? String, "Pedir cita")
        find("campo").typeText(" con el dentista\n\n"); tab("Tareas")
        XCTAssertTrue(there("Pedir cita con el dentista").appears(within: patience)); XCTAssertFalse(there("Pedir cita").exists, "the same one, written on")
    }
    /// Locked with something written: the lock screen says what went in, over the running block, and back in the app nothing has changed.
    /// Touched, it opens the app where it can be taken back: locked, iOS does nothing with the buttons of a live activity, so it has none.
    func testOnTheLockScreen() {
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard"), lock = NSSelectorFromString("pressLockButton")
        launch(); open(); find("campo").typeText("Llamar a Marta mañana a las 10\nEnviar la factura el lunes\nPan y pilas"); XCUIDevice.shared.perform(lock); Thread.sleep(forTimeInterval: 1.5)
        XCUIDevice.shared.press(.home); XCTAssertTrue(system.staticTexts["3 cosas apuntadas"].firstMatch.appears(within: patience)); XCTAssertFalse(system.buttons["Deshacer"].firstMatch.exists); picture("bloqueo-1")
        // Touched, the app. With another card behind, the first touch only opens the pile.
        let card = system.staticTexts["3 cosas apuntadas"].firstMatch; card.tap(); if !app.wait(for: .runningForeground, timeout: 4) { card.tap() }
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: patience)); XCTAssertTrue(find("campo").appears(within: patience)); XCTAssertEqual(find("campo").value as? String, "Pan y pilas", "one goes on where one was"); XCTAssertTrue(find("deshacer-apuntado").exists)
        find("campo").typeText("\n\n"); tab("Tareas"); XCTAssertTrue(listed(there("Pan y pilas")))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Pan y pilas'")).count, 1)
    }
    /// A notice of the block about to begin would cover the title in the picture.
    private func quiet() {
        let notice = XCUIApplication(bundleIdentifier: "com.apple.springboard").otherElements["NotificationShortLookView"].firstMatch
        if notice.exists { notice.swipeUp(); _ = notice.leaves(within: patience) }
    }
    /// What could mean two things is in the list as it was written, and is asked later: one question at a time, one touch.
    func testWhatIsNotClearIsAskedLater() {
        launch(); open(); find("campo").typeText("Cena el viernes 14\nDentista el lunes o el martes\n\n"); tab("Tareas")
        XCTAssertTrue(there("Cena el viernes 14").appears(within: patience)); XCTAssertFalse(find("aclarar-1").exists, "not at that moment")
        app.terminate(); app.launchArguments = ["-ahora", "2026-12-21T16:00:00", "-sinPermisos", "YES", "-mas-tarde", "YES"]; app.launch(); tab("Tareas")
        let first = find("aclarar-1"); XCTAssertTrue(first.appears(within: patience)); XCTAssertTrue(first.label.contains("14 ene")); quiet(); picture("aclarar-1"); first.tap()
        XCTAssertTrue(first.soon(patience) { !first.label.contains("14 ene") }, "the next one"); picture("aclarar-2"); find("aclarar-no").tap()
        XCTAssertTrue(first.leaves(within: patience), "no more"); XCTAssertTrue(listed(there("Dentista el lunes o el martes"))); XCTAssertTrue(listed(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Cena, '")).firstMatch)); picture("aclarado")
    }
    func testWithTheLargestText() {
        app.launchArguments = ["-datos", "ejemplo", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] + same; app.launch(); open()
        find("campo").typeText("Llamar a Marta mañana a las 10\nEnviar la factura el lunes"); XCTAssertTrue(find("destino").isHittable); picture("apuntar-grande")
    }
}
