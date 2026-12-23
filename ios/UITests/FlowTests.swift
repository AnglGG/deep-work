import XCTest

/// XCTest's own waits look for the first time after a whole second, also for what is already there: a third of a run. These look at once.
private extension XCUIElement {
    func soon(_ seconds: TimeInterval, _ done: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while !done() {
            if Date() > end { return false }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return true
    }
    func appears(within seconds: TimeInterval) -> Bool { soon(seconds) { exists } }
    func leaves(within seconds: TimeInterval) -> Bool { soon(seconds) { !exists } }
}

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
        // With its bar up and another day in it, waiting longer brings nothing.
        _ = app.tabBars.firstMatch.appears(within: patience)
        if !app.staticTexts["Lunes 21"].firstMatch.appears(within: 3) { app.terminate(); app.launch() }
    }
    private func find(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func tap(_ id: String) { let e = find(id); XCTAssertTrue(e.appears(within: patience), id); e.tap() }
    private func wait(_ id: String, _ text: String) {
        wait(id, NSPredicate(format: "label CONTAINS %@", text))
    }
    private func wait(_ id: String, _ rule: NSPredicate) {
        let element = find(id)
        XCTAssertTrue(element.soon(patience) { element.exists && rule.evaluate(with: element) }, "\(id): \(find(id).label)")
    }

    /// A tab of the bar, or the action apart.
    private func bar(_ name: String) { let b = app.tabBars.buttons[name].firstMatch; XCTAssertTrue(b.appears(within: patience), name); b.tap() }
    private func title(_ text: String) { XCTAssertTrue(app.staticTexts[text].firstMatch.appears(within: patience), text) }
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
        XCTAssertTrue(field.appears(within: patience)); XCTAssertTrue(app.keyboards.firstMatch.appears(within: patience))
        field.typeText("Dentista el viernes")
        wait("destino", "A la lista, para el viernes")
        field.typeText(" a las 7")
        wait("destino", "Al calendario, el viernes")
        tap("guardar")
        title("Viernes 25"); title("Al calendario, el viernes a las 19:00")
        tap("deshacer")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Dentista'")).firstMatch.leaves(within: patience))
        tap("hoy"); title("Lunes 21")
    }
    /// The control (Control Centre, lock screen, action button): the field ready to write, with the app closed, behind another and over an open sheet.
    func testCaptureFromTheControl() {
        let field = find("campo")
        func ready(_ when: String) { XCTAssertTrue(field.appears(within: patience), when); XCTAssertTrue(app.keyboards.firstMatch.appears(within: patience), when) }
        func control() { CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName("local.angel.deepwork.control" as CFString), nil, nil, true) }
        launch(); app.terminate()
        app.launchArguments += ["-control", "YES"]; app.launch(); ready("closed")
        field.typeText("Comprar pan"); tap("guardar"); title("En la lista"); bar("Tareas"); XCTAssertTrue(find("tarea-b").appears(within: patience))
        XCUIDevice.shared.press(.home); XCTAssertTrue(app.wait(for: .runningBackground, timeout: patience) || app.state == .runningBackgroundSuspended)
        control(); app.activate(); ready("behind"); app.buttons["Cancelar"].firstMatch.tap(); XCTAssertTrue(field.leaves(within: patience))
        // The same app as before: it is still in the list.
        tap("tarea-b"); XCTAssertTrue(find("tarea-titulo").appears(within: patience)); control(); ready("over a sheet"); picture("control-sobre-ficha")
        field.typeText("Llamar al banco"); tap("guardar")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Llamar al banco'")).firstMatch.appears(within: patience))
    }
    private func picture(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }
    /// One block for several things: from the list and written there. Then changed, and undone.
    func testABlockWithSeveralTasks() {
        launch()
        tap("hueco-13:00"); title("¿Qué haces a las 13:00?")
        wait("elegir-f", "Lo primero, era para el viernes")
        tap("elegir-f"); tap("elegir-b"); XCTAssertTrue(find("elegir-b").isSelected); picture("bloque-nuevo")
        find("plan-nueva").tap(); find("plan-nueva").typeText("Llamar al banco\n")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Quitar Llamar al banco'")).firstMatch.appears(within: patience))
        tap("plan-guardar")
        let made = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Bloque de trabajo'")).firstMatch
        XCTAssertTrue(made.appears(within: patience)); XCTAssertTrue(made.label.contains("de 13:00 a 14:00"))
        bar("Tareas"); rows(7); bar("Día")
        tap("bloque-danza"); app.steppers.firstMatch.buttons.firstMatch.tap(); tap("plan-nombre"); XCTAssertTrue(app.keyboards.firstMatch.appears(within: patience)); find("plan-nombre").typeText(" y repaso\n"); tap("elegir-c"); picture("bloque-editar"); tap("plan-guardar")
        wait("bloque-danza", "Práctica 4 de Danza y repaso"); wait("bloque-danza", "de 15:30 a 16:45")
        tap("deshacer"); wait("bloque-danza", "de 15:30 a 17:00")
    }
    /// What is half written survives a finger, a mistake and the app being closed.
    func testNothingWrittenIsLost() {
        launch(); bar("Apuntar"); find("campo").typeText("Idea a medias")
        tap("cancelar"); XCTAssertTrue(app.buttons["Descartar"].firstMatch.appears(within: patience)); app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap()
        XCTAssertEqual(find("campo").value as? String, "Idea a medias")
        app.terminate(); app.launchArguments = ["-ahora", "2026-12-21T11:42:00", "-sinPermisos", "YES"]; app.launch()
        bar("Apuntar"); XCTAssertTrue(find("campo").appears(within: patience)); XCTAssertEqual(find("campo").value as? String, "Idea a medias")
        tap("guardar"); bar("Tareas"); XCTAssertTrue(app.buttons["Idea a medias"].firstMatch.appears(within: patience))
        bar("Apuntar"); XCTAssertEqual(find("campo").value as? String ?? "", "")
    }
    /// A day opens where it begins, and says who had to move.
    func testDaysOpenAtTheirStart() {
        launch(); find("horas").swipeUp(velocity: .fast); tap("dia-2026-12-24"); XCTAssertTrue(find("bloque-j1").appears(within: patience)); XCTAssertTrue(find("bloque-j1").isHittable)
        let gift = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Cumpleaños de Marta'")).firstMatch; XCTAssertTrue(gift.appears(within: patience)); Thread.sleep(forTimeInterval: 0.6); XCTAssertTrue(gift.isHittable, "cumple"); picture("jueves")
        app.buttons["Preparar la presentación de Estudio"].firstMatch.tap(); XCTAssertTrue(find("completar-c").appears(within: patience)); bar("Día")
        tap("hoy"); XCTAssertTrue(find("pausar").appears(within: patience)); XCTAssertTrue(find("pausar").isHittable)
        bar("Apuntar"); find("campo").typeText("Dentista a las 17"); wait("destino", "Llamar al gestor pasa a las 18:00"); tap("guardar")
        tap("terminar"); tap("hueco-11:45"); tap("elegir-f"); tap("elegir-k2"); tap("plan-guardar")
        // An hour, the usual length: it says what is in it and has its buttons without opening it.
        let made = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'accion-' AND label BEGINSWITH 'Empezar, Bloque de trabajo'")).firstMatch
        XCTAssertTrue(made.appears(within: patience)); made.tap(); XCTAssertTrue(find("pausar").appears(within: patience)); picture("una-hora"); tap("pausar"); picture("una-hora-pausa"); tap("terminar")
    }
    /// Typing fast loses nothing.
    func testFastTyping() {
        launch(); tap("bloque-danza"); tap("plan-nombre")
        let text = " con el informe de la semana y la lista de dudas para el profesor"
        find("plan-nombre").typeText(text); XCTAssertEqual(find("plan-nombre").value as? String, "Práctica 4 de Danza" + text)
        tap("plan-guardar"); wait("bloque-danza", "Práctica 4 de Danza" + text)
    }
    func testEditATask() {
        launch(); bar("Tareas"); picture("lista"); tap("tarea-c")
        wait("tarea-fecha", "el jueves"); app.switches.firstMatch.switches.firstMatch.tap(); XCTAssertTrue(find("tarea-fecha").leaves(within: patience)); app.switches.firstMatch.switches.firstMatch.tap(); wait("tarea-fecha", "hoy")
        tap("prioridad"); app.buttons["Alta"].firstMatch.tap()
        find("tarea-titulo").tap(); find("tarea-titulo").typeText(" y ensayarla\n"); picture("tarea")
        tap("listo"); wait("tarea-c", "Preparar la presentación de Estudio y ensayarla, prioridad alta, Estudio, hoy")
        tap("tarea-c"); app.swipeUp(); tap("ficha-Borrar"); XCTAssertTrue(find("tarea-c").leaves(within: patience)); tap("deshacer"); XCTAssertTrue(find("tarea-c").appears(within: patience))
        tap("tarea-b"); app.swipeUp(); tap("ficha-Poner hora"); title("¿Qué haces a las 13:00?"); XCTAssertTrue(find("elegir-b").isSelected)
        tap("plan-guardar"); XCTAssertTrue(find("tarea-b").leaves(within: patience))
    }
    private func slide(_ id: String, right: Bool) {
        let row = find(id), y = row.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)); XCTAssertTrue(row.appears(within: patience), id)
        let left = y.withOffset(CGVector(dx: right ? 5 : -48, dy: 0)), end = y.withOffset(CGVector(dx: 310, dy: 0))
        (right ? left : end).press(forDuration: 0.02, thenDragTo: right ? end : left, withVelocity: .fast, thenHoldForDuration: 0)
    }
    /// What is done every day, in one gesture each.
    func testOneGesture() {
        launch(); bar("Tareas")
        slide("tarea-b", right: true); title("Hoy a las 13:00, Revisar fotos del otoño"); tap("deshacer"); XCTAssertTrue(find("tarea-b").appears(within: patience))
        slide("tarea-d", right: false); title("Borrada"); tap("deshacer"); XCTAssertTrue(find("tarea-d").appears(within: patience))
        tap("completar-f"); title("Hecha"); tap("deshacer"); XCTAssertTrue(find("tarea-f").appears(within: patience))
        bar("Día"); Thread.sleep(forTimeInterval: 1); find("hueco-13:00").press(forDuration: 0.8); let first = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Mirar la factura de la luz' AND label CONTAINS 'Lo primero'")).firstMatch
        XCTAssertTrue(first.appears(within: patience)); picture("hueco-mantener"); first.tap(); title("Hoy a las 13:00, Mirar la factura de la luz")
        find("horas").firstMatch.swipeLeft(velocity: .fast); title("Martes 22")
    }
    func testMoveStretchAndScroll() {
        launch()
        let hours = find("horas"), block = find("bloque-danza")
        hours.swipeUp(velocity: .slow)
        XCTAssertTrue(block.label.contains("de 15:30 a 17:00"), "a normal scroll picks nothing up")
        bar("Día"); Thread.sleep(forTimeInterval: 1) // Touching where one already is goes back to now.
        XCTAssertTrue(find("pausar").isHittable)
        // Away from the lower edge, where the day scrolls under the finger.
        func away() { let middle = hours.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.6)); middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -170)), withVelocity: .slow, thenHoldForDuration: 0.3) }
        away()
        let hour = block.frame.height / 1.5
        func drag(_ from: CGFloat, _ hours: CGFloat) {
            let start = block.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: from))
            start.press(forDuration: 0.5, thenDragTo: start.withOffset(CGVector(dx: 0, dy: hour * hours)), withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        drag(0.3, 1.25); wait("bloque-danza", "de 16:45 a 18:15"); wait("bloque-gestor", "de 18:15 a 18:45")
        tap("deshacer"); wait("bloque-danza", "de 15:30 a 17:00")
        wait("bloque-gestor", "de 17:30 a 18:00")
        drag(0.93, 0.5); wait("bloque-danza", "de 15:30 a 17:30")
    }
    func testMeasure() {
        launch()
        wait("bloque-pagos", "en marcha")
        tap("paso-k2"); wait("paso-k2", "Desmarcar")
        tap("pausar"); wait("bloque-pagos", "en pausa"); tap("pausar"); wait("bloque-pagos", "en marcha")
        // The clock goes on from 11:42 while the test does the above.
        tap("terminar"); wait("bloque-pagos", NSPredicate(format: "label MATCHES %@", ".*hecho, 1 hora y 4[2-5] minutos.*"))
        tap("accion-danza"); wait("bloque-danza", "en marcha")
    }
    /// The share sheet over the real extension, and what it writes in the open app's list.
    func testShareAPage() {
        launch("vacio")
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        safari.launch()
        safari.open(URL(string: "https://example.com/")!)
        func press(_ e: XCUIElement) { XCTAssertTrue(e.appears(within: 10), e.description); e.tap() }
        let menu = safari.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'MoreMenuButton'")).firstMatch, share = safari.buttons["ShareButton"].firstMatch
        XCTAssertTrue(safari.staticTexts["Learn more"].firstMatch.appears(within: 15)); press(menu)
        // Safari redraws its bar when the page arrives, and that touch can be lost.
        if !share.appears(within: patience) { press(menu) }
        press(share); press(safari.cells["Deep Work"].firstMatch)
        // XCUITest can look inside an extension but not touch it: the touch goes by its place.
        let save = XCUIApplication(bundleIdentifier: "local.angel.deepwork.ios.share").buttons["guardar"].firstMatch
        XCTAssertTrue(save.appears(within: 10))
        // The sheet is still coming up: its place counts once it stops.
        var place = CGRect.zero
        while place != save.frame { place = save.frame; Thread.sleep(forTimeInterval: 0.5) }
        safari.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: place.midX, dy: place.midY)).tap()
        XCTAssertTrue(save.leaves(within: patience))
        app.activate(); bar("Tareas")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Abrir el enlace de Example Domain'")).firstMatch.appears(within: patience))
    }
    /// The app open at midnight: today is the new day.
    func testMidnight() {
        app.launchArguments = ["-datos", "ejemplo", "-ahora", "2026-12-21T23:59:48", "-sinPermisos", "YES"]; app.launch()
        title("Lunes 21"); XCTAssertTrue(app.staticTexts["Martes 22"].firstMatch.appears(within: 20)); XCTAssertFalse(find("hoy").exists)
    }
    /// Not read, or nothing from the Mac yet: neither «Nada pendiente» nor a free day.
    func testWhatIsNotKnownIsNotEmpty() {
        launch("nuevo"); XCTAssertTrue(app.staticTexts["Aún no ha llegado nada del Mac"].firstMatch.appears(within: patience)); XCTAssertFalse(find("hueco-11:45").exists); picture("nuevo-dia")
        bar("Tareas"); title("Aún no ha llegado nada del Mac"); XCTAssertFalse(app.staticTexts["Nada pendiente"].exists); picture("nuevo-tareas")
        app.launchArguments = ["-datos", "ilegible", "-ahora", "2026-12-21T11:42:00", "-sinPermisos", "YES"]; app.terminate(); app.launch()
        title("No se han podido leer tus datos"); XCTAssertFalse(app.tabBars.firstMatch.exists); picture("ilegible")
        app.buttons["Probar otra vez"].firstMatch.tap(); title("No se han podido leer tus datos")
        // Once it can be read, the button opens the app as always.
        app.launchArguments[1] = "ilegible-un-rato"; app.terminate(); app.launch(); title("No se han podido leer tus datos")
        let bars = app.tabBars.firstMatch, again = app.buttons["Probar otra vez"].firstMatch
        for _ in 0..<30 where !bars.exists { if again.exists { again.tap() }; _ = bars.waitForExistence(timeout: 1) }
        XCTAssertTrue(bars.exists, "the app opens once its file can be read"); XCTAssertFalse(app.staticTexts["No se han podido leer tus datos"].exists)
        launch("vacio"); XCTAssertTrue(find("hueco-11:45").appears(within: patience)); bar("Tareas"); title("Nada pendiente")
    }
    func testEmptyAndLargestText() {
        launch("vacio", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        bar("Tareas"); title("Nada pendiente"); picture("vacio-grande")
        bar("Apuntar"); find("campo").typeText("Comprar pan"); XCTAssertTrue(find("guardar").isHittable); picture("apuntar-grande"); tap("guardar")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Comprar pan'")).firstMatch.appears(within: patience)); picture("lista-grande")
        bar("Día"); picture("dia-grande")
    }
}
