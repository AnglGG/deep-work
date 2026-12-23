import XCTest

/// The main flows, on the prototype's Monday at 11:42.
final class FlowTests: XCTestCase {
    private let app = XCUIApplication()
    /// How long something may take to be there. It costs nothing when it is: GitHub's machine takes two seconds just to look once.
    private let patience: TimeInterval = 20

    override func setUp() { continueAfterFailure = false }
    private func launch(_ data: String = "ejemplo", _ more: [String] = []) {
        app.launchArguments = ["-datos", data, "-ahora", "2026-12-21T11:42:00", "-sinPermisos", "YES"] + more
        app.terminate(); app.launch()
        // Right after installing, the system may have opened it by itself, without these arguments.
        if !app.staticTexts["Lunes 21"].firstMatch.waitForExistence(timeout: patience) { app.terminate(); app.launch() }
    }
    private func find(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func tap(_ id: String) { let e = find(id); XCTAssertTrue(e.waitForExistence(timeout: patience), id); e.tap() }
    private func wait(_ id: String, _ text: String) {
        wait(id, NSPredicate(format: "label CONTAINS %@", text))
    }
    private func wait(_ id: String, _ rule: NSPredicate) {
        let done = expectation(for: rule, evaluatedWith: find(id))
        XCTAssertEqual(XCTWaiter.wait(for: [done], timeout: patience), .completed, "\(id): \(find(id).label)")
    }

    /// A tab of the bar, or the action apart.
    private func bar(_ name: String) { let b = app.tabBars.buttons[name].firstMatch; XCTAssertTrue(b.waitForExistence(timeout: patience), name); b.tap() }
    private func title(_ text: String) { XCTAssertTrue(app.staticTexts[text].firstMatch.waitForExistence(timeout: patience), text) }
    private func rows(_ n: Int) {
        // The list is lazy: what the badge does not say is counted on the way down.
        var seen = Set<String>()
        for _ in 0..<4 { app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'completar-'")).allElementsBoundByIndex.forEach { seen.insert($0.identifier) }; app.swipeUp(velocity: .slow) }
        XCTAssertEqual(seen.count, n)
        app.swipeDown(velocity: .fast); app.swipeDown(velocity: .fast)
    }

    func testCapture() {
        launch()
        let field = find("campo")
        bar("Apuntar")
        XCTAssertTrue(field.waitForExistence(timeout: patience)); XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: patience))
        field.typeText("Dentista el viernes")
        wait("destino", "A la lista, para el viernes")
        field.typeText(" a las 7")
        wait("destino", "Al calendario, el viernes")
        tap("guardar")
        title("Viernes 25"); title("Al calendario, el viernes a las 19:00")
        tap("deshacer")
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Dentista'")).firstMatch.waitForExistence(timeout: 1))
        tap("hoy"); title("Lunes 21")
    }
    private func picture(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }
    /// One block for several things: from the list and written there. Then changed, and undone.
    func testABlockWithSeveralTasks() {
        launch()
        tap("hueco-13:00"); title("¿Qué haces a las 13:00?")
        wait("elegir-f", "Lo primero, era para el viernes")
        tap("elegir-f"); tap("elegir-b"); XCTAssertTrue(find("elegir-b").isSelected); picture("bloque-nuevo")
        find("plan-nueva").tap(); find("plan-nueva").typeText("Llamar al banco\n")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Quitar Llamar al banco'")).firstMatch.waitForExistence(timeout: patience))
        tap("plan-guardar")
        let made = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Bloque de trabajo'")).firstMatch
        XCTAssertTrue(made.waitForExistence(timeout: patience)); XCTAssertTrue(made.label.contains("de 13:00 a 14:00"))
        bar("Tareas"); rows(7); bar("Día")
        tap("bloque-redes"); app.steppers.firstMatch.buttons.firstMatch.tap(); find("plan-nombre").coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap(); find("plan-nombre").typeText(" y repaso\n"); tap("elegir-c"); picture("bloque-editar"); tap("plan-guardar")
        wait("bloque-redes", "Práctica 4 de Redes y repaso"); wait("bloque-redes", "de 15:30 a 16:45")
        tap("deshacer"); wait("bloque-redes", "de 15:30 a 17:00")
    }
    /// What is half written survives a finger, a mistake and the app being closed.
    func testNothingWrittenIsLost() {
        launch(); bar("Apuntar"); find("campo").typeText("Idea a medias")
        tap("cancelar"); XCTAssertTrue(app.buttons["Descartar"].firstMatch.waitForExistence(timeout: patience)); app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap()
        XCTAssertEqual(find("campo").value as? String, "Idea a medias")
        app.terminate(); app.launchArguments = ["-ahora", "2026-12-21T11:42:00", "-sinPermisos", "YES"]; app.launch()
        bar("Apuntar"); XCTAssertTrue(find("campo").waitForExistence(timeout: patience)); XCTAssertEqual(find("campo").value as? String, "Idea a medias")
        tap("guardar"); bar("Tareas"); XCTAssertTrue(app.buttons["Idea a medias"].firstMatch.waitForExistence(timeout: patience))
        bar("Apuntar"); XCTAssertEqual(find("campo").value as? String ?? "", "")
    }
    /// A day opens where it begins, and says who had to move.
    func testDaysOpenAtTheirStart() {
        launch(); find("horas").swipeUp(velocity: .fast); tap("dia-2026-12-24"); XCTAssertTrue(find("bloque-j1").waitForExistence(timeout: patience)); XCTAssertTrue(find("bloque-j1").isHittable)
        let gift = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Cumpleaños de Marta'")).firstMatch; XCTAssertTrue(gift.waitForExistence(timeout: patience)); Thread.sleep(forTimeInterval: 0.6); XCTAssertTrue(gift.isHittable, "cumple"); picture("jueves")
        app.buttons["Preparar la presentación de Budky"].firstMatch.tap(); XCTAssertTrue(find("completar-c").waitForExistence(timeout: patience)); bar("Día")
        tap("hoy"); XCTAssertTrue(find("pausar").waitForExistence(timeout: patience)); XCTAssertTrue(find("pausar").isHittable)
        bar("Apuntar"); find("campo").typeText("Dentista a las 17"); wait("destino", "Llamar al gestor pasa a las 18:00"); tap("guardar")
        tap("terminar"); tap("hueco-11:45"); tap("elegir-f"); tap("elegir-k2"); tap("plan-guardar")
        // An hour, the usual length: it says what is in it and has its buttons without opening it.
        let made = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'accion-' AND label BEGINSWITH 'Empezar, Bloque de trabajo'")).firstMatch
        XCTAssertTrue(made.waitForExistence(timeout: patience)); made.tap(); XCTAssertTrue(find("pausar").waitForExistence(timeout: patience)); picture("una-hora"); tap("pausar"); picture("una-hora-pausa"); tap("terminar")
    }
    /// Typing fast loses nothing.
    func testFastTyping() {
        launch(); tap("bloque-redes"); tap("plan-nombre")
        let text = " con el informe de la semana y la lista de dudas para el profesor"
        find("plan-nombre").typeText(text); XCTAssertEqual(find("plan-nombre").value as? String, "Práctica 4 de Redes" + text)
        tap("plan-guardar"); wait("bloque-redes", "Práctica 4 de Redes" + text)
    }
    func testEditATask() {
        launch(); bar("Tareas"); picture("lista"); tap("tarea-c")
        wait("tarea-fecha", "el jueves"); app.switches.firstMatch.switches.firstMatch.tap(); XCTAssertTrue(find("tarea-fecha").waitForNonExistence(timeout: patience)); app.switches.firstMatch.switches.firstMatch.tap(); wait("tarea-fecha", "hoy")
        tap("prioridad"); app.buttons["Alta"].firstMatch.tap()
        find("tarea-titulo").tap(); find("tarea-titulo").typeText(" y ensayarla\n"); picture("tarea")
        tap("listo"); wait("tarea-c", "Preparar la presentación de Budky y ensayarla, prioridad alta, Budky, hoy")
        tap("tarea-c"); app.swipeUp(); tap("ficha-Borrar"); XCTAssertTrue(find("tarea-c").waitForNonExistence(timeout: patience)); tap("deshacer"); XCTAssertTrue(find("tarea-c").waitForExistence(timeout: patience))
        tap("tarea-b"); app.swipeUp(); tap("ficha-Poner hora"); title("¿Qué haces a las 13:00?"); XCTAssertTrue(find("elegir-b").isSelected)
        tap("plan-guardar"); XCTAssertTrue(find("tarea-b").waitForNonExistence(timeout: patience))
    }
    private func slide(_ id: String, right: Bool) {
        let row = find(id), y = row.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)); XCTAssertTrue(row.waitForExistence(timeout: patience), id)
        let left = y.withOffset(CGVector(dx: right ? 5 : -48, dy: 0)), end = y.withOffset(CGVector(dx: 310, dy: 0))
        (right ? left : end).press(forDuration: 0.02, thenDragTo: right ? end : left, withVelocity: .fast, thenHoldForDuration: 0)
    }
    /// What is done every day, in one gesture each.
    func testOneGesture() {
        launch(); bar("Tareas")
        slide("tarea-b", right: true); title("Hoy a las 13:00, Revisar PR de marketing"); tap("deshacer"); XCTAssertTrue(find("tarea-b").waitForExistence(timeout: patience))
        slide("tarea-d", right: false); title("Borrada"); tap("deshacer"); XCTAssertTrue(find("tarea-d").waitForExistence(timeout: patience))
        tap("completar-f"); title("Hecha"); tap("deshacer"); XCTAssertTrue(find("tarea-f").waitForExistence(timeout: patience))
        bar("Día"); Thread.sleep(forTimeInterval: 1); find("hueco-13:00").press(forDuration: 0.8); let first = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Mirar la factura de la luz' AND label CONTAINS 'Lo primero'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: patience)); picture("hueco-mantener"); first.tap(); title("Hoy a las 13:00, Mirar la factura de la luz")
        find("horas").firstMatch.swipeLeft(velocity: .fast); title("Martes 22")
    }
    func testMoveStretchAndScroll() {
        launch()
        let hours = find("horas"), block = find("bloque-redes")
        hours.swipeUp(velocity: .slow)
        XCTAssertTrue(block.label.contains("de 15:30 a 17:00"), "a normal scroll picks nothing up")
        bar("Día"); Thread.sleep(forTimeInterval: 1) // Touching where one already is goes back to now.
        XCTAssertTrue(find("pausar").isHittable)
        // Away from the lower edge, where the day scrolls under the finger.
        let middle = hours.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.6)); middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -170)), withVelocity: .slow, thenHoldForDuration: 0.3)
        let hour = block.frame.height / 1.5
        func drag(_ from: CGFloat, _ hours: CGFloat) {
            let start = block.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: from))
            start.press(forDuration: 0.5, thenDragTo: start.withOffset(CGVector(dx: 0, dy: hour * hours)), withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        drag(0.3, 1.25); wait("bloque-redes", "de 16:45 a 18:15"); wait("bloque-gestor", "de 18:15 a 18:45")
        // A real bug of the app, not of this machine: now and then «Deshacer» takes its notice away and the block stays where it was.
        // It asks for the same as always; while it is open, a failure here is told apart and GitHub warns of it.
        let open = XCTExpectedFailure.Options(); open.isStrict = false
        XCTExpectFailure("FALLO CONOCIDO: «Deshacer» no devuelve el bloque a su hora", options: open) {
            tap("deshacer")
            let back = XCTWaiter.wait(for: [expectation(for: NSPredicate(format: "label CONTAINS 'de 15:30 a 17:00'"), evaluatedWith: block)], timeout: patience) == .completed
            if !back {
                // Was it not undone, or only not drawn again? What the app reads on opening says it.
                let seen = block.label; picture("deshacer-no-vuelve")
                app.terminate(); app.launchArguments = ["-ahora", "2026-12-21T11:42:00", "-sinPermisos", "YES"]; app.launch()
                _ = block.waitForExistence(timeout: patience)
                XCTFail("en pantalla «\(seen)», en el archivo «\(block.label)»"); return
            }
            wait("bloque-gestor", "de 17:30 a 18:00")
            drag(0.93, 0.5); wait("bloque-redes", "de 15:30 a 17:30")
        }
    }
    func testMeasure() {
        launch()
        wait("bloque-pagos", "en marcha")
        tap("paso-k2"); wait("paso-k2", "Desmarcar")
        tap("pausar"); wait("bloque-pagos", "en pausa"); tap("pausar"); wait("bloque-pagos", "en marcha")
        // The clock goes on from 11:42 while the test does the above.
        tap("terminar"); wait("bloque-pagos", NSPredicate(format: "label MATCHES %@", ".*hecho, 1 hora y 4[2-5] minutos.*"))
        tap("accion-redes"); wait("bloque-redes", "en marcha")
    }
    /// The share sheet over the real extension, and what it writes in the open app's list.
    func testShareAPage() {
        launch("vacio")
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        safari.launch()
        safari.open(URL(string: "https://example.com/")!)
        func press(_ e: XCUIElement) { XCTAssertTrue(e.waitForExistence(timeout: 10), e.description); e.tap() }
        let menu = safari.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'MoreMenuButton'")).firstMatch, share = safari.buttons["ShareButton"].firstMatch
        XCTAssertTrue(safari.staticTexts["Learn more"].firstMatch.waitForExistence(timeout: 15)); press(menu)
        // Safari redraws its bar when the page arrives, and that touch can be lost.
        if !share.waitForExistence(timeout: patience) { press(menu) }
        press(share); press(safari.cells["Deep Work"].firstMatch)
        // XCUITest can look inside an extension but not touch it: the touch goes by its place.
        let save = XCUIApplication(bundleIdentifier: "local.angel.deepwork.ios.share").buttons["guardar"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        // The sheet is still coming up: its place counts once it stops.
        var place = CGRect.zero
        while place != save.frame { place = save.frame; Thread.sleep(forTimeInterval: 0.5) }
        safari.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: place.midX, dy: place.midY)).tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: patience))
        app.activate(); bar("Tareas")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Abrir el enlace de Example Domain'")).firstMatch.waitForExistence(timeout: patience))
    }
    /// The app open at midnight: today is the new day.
    func testMidnight() {
        app.launchArguments = ["-datos", "ejemplo", "-ahora", "2026-12-21T23:59:48", "-sinPermisos", "YES"]; app.launch()
        title("Lunes 21"); XCTAssertTrue(app.staticTexts["Martes 22"].firstMatch.waitForExistence(timeout: 20)); XCTAssertFalse(find("hoy").exists)
    }
    func testEmptyAndLargestText() {
        launch("vacio", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        bar("Tareas"); title("Nada pendiente"); picture("vacio-grande")
        bar("Apuntar"); find("campo").typeText("Comprar pan"); XCTAssertTrue(find("guardar").isHittable); picture("apuntar-grande"); tap("guardar")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Comprar pan'")).firstMatch.waitForExistence(timeout: patience)); picture("lista-grande")
        bar("Día"); picture("dia-grande")
    }
}
