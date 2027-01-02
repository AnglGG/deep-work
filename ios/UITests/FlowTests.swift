import XCTest

/// XCTest's own waits look for the first time after a whole second, also for what is already there: a third of a run. These look at once.
extension XCUIElement {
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
    /// Seen whole, where it stays: while a day slides in it is there already, and cannot be pressed.
    func settles(within seconds: TimeInterval) -> Bool { soon(seconds) { exists && isHittable } }
}

/// The main flows, on the prototype's Monday at 11:42.
final class FlowTests: XCTestCase {
    private let app = XCUIApplication()
    /// How long something may take to be there. It costs nothing when it is: GitHub's machine takes two seconds just to look once.
    private let patience: TimeInterval = 20

    override func setUp() { continueAfterFailure = false }
    private func launch(_ data: String = "ejemplo", _ more: [String] = [], asks: Bool = false, folded: Bool = false) {
        app.launchArguments = ["-datos", data, "-ahora", "2026-12-21T11:42:00", asks ? "-preguntar" : "-sinPermisos", "YES", "-mas-tarde", folded ? "NO" : "YES"] + more
        app.terminate(); app.launch()
        // Right after installing, the system may have opened it by itself, without these arguments.
        // With its bar up and another day in it, waiting longer brings nothing.
        _ = app.tabBars.firstMatch.appears(within: patience)
        if !app.staticTexts["Lunes 21"].firstMatch.appears(within: 3) { app.terminate(); app.launch() }
    }
    private func find(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func tap(_ id: String) { let e = find(id); XCTAssertTrue(id.hasPrefix("tarea-") || id.hasPrefix("completar-") ? listed(id) : e.appears(within: patience), id); e.tap() }
    /// In the list, however far down: it is lazy, and what is not near is not there. Above the bar of tabs, where it can be touched.
    private func listed(_ id: String) -> Bool {
        let row = find(id); _ = row.appears(within: 3)
        func near() -> Bool { row.exists && row.frame.maxY < app.tabBars.firstMatch.frame.minY }
        for _ in 0..<8 where !near() && !app.otherElements["plan-guardar"].exists { app.swipeUp(velocity: .slow); _ = row.appears(within: 1) }
        return row.exists
    }
    /// To the end of a panel. The first swipe may only open it whole, and what is further down is not there until it is near.
    private func down(to id: String) {
        XCTAssertTrue(find("plan-guardar").appears(within: patience)); for _ in 0..<6 where !(find(id).exists && find(id).isHittable) { app.swipeUp(); _ = find(id).settles(within: 1) }
    }
    private func wait(_ id: String, _ text: String) {
        wait(id, NSPredicate(format: "label CONTAINS %@", text))
    }
    private func wait(_ id: String, _ rule: NSPredicate) {
        let element = find(id)
        XCTAssertTrue(element.soon(patience) { element.exists && rule.evaluate(with: element) }, "\(id): \(find(id).label)")
    }

    /// Written: Return finishes the line, and on an empty one, everything.
    private func over() { find("campo").typeText("\n\n") }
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
        wait("destino", "Para el viernes")
        field.typeText(" a las 7")
        wait("destino", "El viernes a las 19:00"); picture("apuntar-hora"); over()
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
        field.typeText("Comprar pan"); over(); title("En la lista"); bar("Tareas"); XCTAssertTrue(find("tarea-b").appears(within: patience))
        XCUIDevice.shared.press(.home); XCTAssertTrue(app.wait(for: .runningBackground, timeout: patience) || app.state == .runningBackgroundSuspended)
        control(); app.activate(); ready("behind"); field.typeText("\n"); XCTAssertTrue(field.leaves(within: patience), "nothing written, nothing saved")
        // The same app as before: it is still in the list.
        tap("tarea-b"); XCTAssertTrue(find("tarea-titulo").appears(within: patience)); control(); ready("over a sheet"); picture("control-sobre-ficha")
        field.typeText("Llamar al banco"); over()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Llamar al banco'")).firstMatch.appears(within: patience))
    }
    private func picture(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }
    /// «Sin asignar»: seen apart, one taken from its card and another from its row, and given back.
    func testTakesOneOfNobodys() {
        launch(); bar("Tareas"); wait("sin-asignar", "Sin asignar, 3"); XCTAssertFalse(find("tarea-n1").exists); picture("libres-1-mias")
        tap("sin-asignar"); title("Sin asignar"); XCTAssertTrue(find("libre-n1").appears(within: patience)); XCTAssertFalse(find("completar-n1").exists); picture("libres-2-sin-asignar")
        tap("libre-n1"); wait("libre-texto", "transportistas"); picture("libres-3-ficha")
        tap("ficha-asignarme"); title("Asignada a ti"); XCTAssertTrue(find("libre-n1").leaves(within: patience))
        tap("backlog"); XCTAssertTrue(find("libre-n4").appears(within: patience)); picture("libres-4-backlog")
        tap("asignarme-n4"); title("Asignada a ti, fuera del Backlog"); XCTAssertTrue(find("libre-n4").leaves(within: patience))
        tap("deshacer"); XCTAssertTrue(find("libre-n4").appears(within: patience))
        tap("sin-asignar"); XCTAssertTrue(find("tarea-n1").appears(within: patience)); XCTAssertFalse(find("tarea-n4").exists); picture("libres-5-ya-mia")
        launch("libres"); bar("Tareas"); wait("sin-asignar-nota", "No te queda nada"); picture("libres-6-nada-mio")
        tap("asignarme-n1"); XCTAssertTrue(find("tarea-n1").appears(within: patience)); XCTAssertTrue(find("sin-asignar-nota").leaves(within: patience))
        launch("vacio"); bar("Tareas"); title("Nada pendiente"); XCTAssertFalse(find("sin-asignar").exists)
    }
    private var question: XCUIElement { app.alerts["¿Te aviso cuando sea la hora?"] }
    private func write(_ text: String) {
        bar("Apuntar"); XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: patience)); find("campo").typeText(text); over()
    }
    /// The notices are offered when something gets an hour or a block is used, not before, and only once.
    func testNoticesAreOfferedOnce() {
        launch(asks: true)
        bar("Tareas"); tap("completar-b"); XCTAssertFalse(question.waitForExistence(timeout: 2), "completing something is no reason")
        write("Dentista el viernes a las 7"); XCTAssertTrue(question.waitForExistence(timeout: patience)); picture("pregunta")
        question.buttons["Ahora no"].tap(); XCTAssertTrue(question.waitForNonExistence(timeout: patience))
        write("Correr el sábado a las 10"); XCTAssertFalse(question.waitForExistence(timeout: 2), "answered, it does not come back")
        // Said to Siri: with the first thing he does here, not on opening.
        launch("ejemplo", ["-avisar", "YES"], asks: true); XCTAssertFalse(question.waitForExistence(timeout: 2)); bar("Tareas"); tap("completar-b"); XCTAssertTrue(question.waitForExistence(timeout: patience))
        // Wanted from a panel that opens another: when both are gone.
        launch(asks: true); bar("Tareas"); tap("tarea-c")
        due("Sin fecha", "ninguna"); due("Hoy", "Hoy")
        tap("ficha-Poner hora"); XCTAssertFalse(question.waitForExistence(timeout: 2)); tap("cancelar"); XCTAssertTrue(question.waitForExistence(timeout: patience))
        // Planned on the Mac and only used here: ending a block, and looking at one.
        launch(asks: true); XCTAssertFalse(question.exists); tap("terminar"); XCTAssertTrue(question.waitForExistence(timeout: patience))
        launch(asks: true); tap("bloque-danza"); XCTAssertTrue(find("plan-nueva").waitForExistence(timeout: patience)); XCTAssertFalse(question.exists, "never over a panel")
        tap("cancelar"); XCTAssertTrue(question.waitForExistence(timeout: patience))
    }
    /// What iOS says it has, a moment from now.
    private func system(_ rule: String, _ words: String...) { wait("avisos-de-ios", NSPredicate(format: rule, argumentArray: words)) }
    /// «Ahora no» leaves the app its place in Ajustes, and nothing is scheduled.
    func testSayingNoGivesNothing() throws {
        launch("ejemplo", ["-verAvisos", "YES"], asks: true); system("label BEGINSWITH 'permiso'")
        // iOS remembers it, also when the app is deleted.
        try XCTSkipIf(find("avisos-de-ios").label.hasPrefix("permiso 2"), "allowed before in this simulator")
        tap("terminar"); XCTAssertTrue(question.waitForExistence(timeout: patience)); question.buttons["Ahora no"].tap()
        system("label BEGINSWITH 'permiso 3, cartel 1, bloqueo 1' AND label CONTAINS 'esperan 0:'")
        write("Correr el sábado a las 10"); Thread.sleep(forTimeInterval: 2); system("label CONTAINS 'esperan 0:'")
    }
    /// Answers «Avisarme», and iOS's own question the first time in each simulator.
    private func allow() {
        tap("terminar"); XCTAssertTrue(question.waitForExistence(timeout: patience)); question.buttons["Avisarme"].tap()
        let yes = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons.matching(NSPredicate(format: "label IN {'Permitir', 'Allow'}")).firstMatch
        if yes.waitForExistence(timeout: 5) { yes.tap() }
        system("label BEGINSWITH 'permiso 2'")
    }
    /// The app asks and is allowed; it goes on, with what iOS answers to each notice.
    func testSayingYesIsHeard() {
        launch("ejemplo", ["-verAvisos", "YES"], asks: true); allow(); XCTAssertFalse(question.exists)
        system("label CONTAINS 'gestor=' OR label CONTAINS 'Source is not authorized'"); XCTAssertEqual(app.state, .runningForeground)
    }
    /// With the notices really allowed: they are scheduled, follow every change and are there when the app is opened again.
    func testSayingYesGivesThem() throws {
        launch("ejemplo", ["-verAvisos", "YES"], asks: true); allow()
        system("label CONTAINS 'gestor=' OR label CONTAINS 'rechazado'")
        // iOS 27.2's simulator says it is allowed and refuses them all until it is started again (a bare app too): there is nothing to follow, only what the app says of it.
        let said = find("avisos-de-ios").label
        if said.contains("rechazado") {
            XCTAssertTrue(said.contains("Source is not authorized"), said)
            XCTAssertTrue(app.staticTexts["Los avisos no están saliendo."].firstMatch.waitForExistence(timeout: patience)); picture("no-salen")
            print("FALLO CONOCIDO: este simulador rechaza los avisos hasta reiniciarlo con el permiso dado; no se ha comprobado que se programen")
            throw XCTSkip("this simulator refuses them until it is started again with the permission given")
        }
        XCTAssertFalse(app.staticTexts["Los avisos no están saliendo."].exists)
        system("label CONTAINS %@ AND label CONTAINS %@", "Práctica 4 de Danza=15:30:00", "Llamar al gestor=17:30:00")
        system("label CONTAINS %@", "Hoy: 2 cosas=08:58:59") // Tomorrow's: what is due, and that Marta's birthday is on Thursday.
        write("Dentista mañana a las 19"); system("label CONTAINS %@", "Dentista=19:00:00"); tap("hoy")
        let hours = find("horas"), middle = hours.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.6)), block = find("bloque-danza")
        // However tall the hours are: under the header, with room below it to be dragged. A drag may go further than it says, so it is looked at again.
        for _ in 0..<10 {
            let off = block.exists ? 300 - block.frame.minY : -170; if abs(off) < 30 { break }
            middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: max(-170, min(170, off)))), withVelocity: .slow, thenHoldForDuration: 0.3); Thread.sleep(forTimeInterval: 0.6)
        }
        let hour = block.frame.height / 1.5, start = block.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.3))
        start.press(forDuration: 0.5, thenDragTo: start.withOffset(CGVector(dx: 0, dy: hour * 1.25)), withVelocity: .slow, thenHoldForDuration: 0.2)
        wait("bloque-danza", "de 16:45 a 18:15"); system("label CONTAINS %@ AND label CONTAINS %@", "Práctica 4 de Danza=16:45:00", "Llamar al gestor=18:15:00")
        tap("bloque-gestor"); down(to: "ficha-Quitar"); tap("ficha-Quitar"); system("NOT (label CONTAINS %@)", "Llamar al gestor=")
        tap("accion-danza"); wait("bloque-danza", "en marcha"); system("NOT (label CONTAINS %@)", "Práctica 4 de Danza=")
        // From nothing, with what the last time left.
        app.terminate(); app.launchArguments = ["-ahora", "2026-12-21T11:50:00", "-verAvisos", "YES"]; app.launch()
        system("label BEGINSWITH 'permiso 2' AND label CONTAINS %@ AND label CONTAINS %@ AND NOT (label CONTAINS 'gestor')", "Trabajo de Arte=21:15:00", "Dentista=19:00:00"); XCTAssertFalse(question.exists)
    }
    /// Over the app he has, with its data, its permission and its notices (`ios/upgrade.sh` leaves them there).
    func testOpensOverTheOlderApp() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["OVER_THE_OLDER_APP"] == nil, "only from ios/upgrade.sh")
        app.launchArguments = ["-verAvisos", "YES"]; app.launch()
        system("label BEGINSWITH 'permiso 2' AND label CONTAINS 'esperan 2:' AND label CONTAINS %@ AND label CONTAINS %@", "Pagar la luz=08:58:59", "Dentista=19:00:00")
        XCTAssertFalse(question.exists); bar("Tareas"); XCTAssertTrue(app.buttons["Completar Pagar la luz"].firstMatch.waitForExistence(timeout: patience)); picture("tras-actualizar")
        // Changed with the new one, they follow.
        write("Correr mañana a las 10"); system("label CONTAINS 'esperan 3:'"); XCTAssertFalse(question.waitForExistence(timeout: 2)); app.terminate(); app.launch(); system("label CONTAINS 'esperan 3:'")
    }
    /// One block for several things: from the list and written there. Then changed, and undone.
    func testABlockWithSeveralTasks() {
        launch()
        tap("hueco-13:00"); title("¿Qué haces a las 13:00?")
        wait("elegir-f", "Lo primero, era para el viernes")
        tap("elegir-f"); down(to: "elegir-b"); tap("elegir-b"); XCTAssertTrue(find("elegir-b").isSelected); picture("bloque-nuevo")
        find("plan-nueva").tap(); find("plan-nueva").typeText("Llamar al banco\n")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Quitar Llamar al banco'")).firstMatch.appears(within: patience))
        // Written with return, the keyboard goes and comes back, and the panel with it: pressed on the way, it misses.
        var place = CGRect.null, quiet = 0; _ = find("plan-guardar").soon(patience) { let now = find("plan-guardar").frame; quiet = now == place ? quiet + 1 : 0; place = now; return quiet > 4 }
        tap("plan-guardar")
        let made = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Bloque de trabajo'")).firstMatch
        XCTAssertTrue(made.appears(within: patience)); XCTAssertTrue(made.label.contains("de 13:00 a 14:00"))
        bar("Tareas"); rows(12); bar("Día")
        tap("bloque-danza"); app.steppers.firstMatch.buttons.firstMatch.tap(); tap("plan-nombre"); XCTAssertTrue(app.keyboards.firstMatch.appears(within: patience)); find("plan-nombre").typeText(" y repaso\n"); down(to: "elegir-c"); tap("elegir-c"); picture("bloque-editar"); tap("plan-guardar")
        wait("bloque-danza", "Práctica 4 de Danza y repaso"); wait("bloque-danza", "de 15:30 a 16:45")
        tap("deshacer"); wait("bloque-danza", "de 15:30 a 17:00")
    }
    /// What is half written in a block is not lost: with the app closed, and with a button that is not «Guardar».
    func testNothingWrittenInABlockIsLost() {
        launch(); tap("bloque-danza"); find("plan-nueva").tap(); find("plan-nueva").typeText("Llamar al banco\n")
        let written = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Quitar Llamar al banco'")).firstMatch; XCTAssertTrue(written.appears(within: patience))
        app.terminate(); app.launchArguments = ["-ahora", "2026-12-21T11:42:00", "-sinPermisos", "YES"]; app.launch()
        XCTAssertTrue(written.appears(within: patience), "the sheet is there again, as it was")
        let handle = app.navigationBars.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)); handle.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
        XCTAssertTrue(find("plan-guardar").appears(within: patience)); XCTAssertTrue(written.appears(within: patience), "pulled down, it stays")
        tap("cancelar"); XCTAssertTrue(app.buttons["Descartar"].firstMatch.appears(within: patience)); app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.3)).tap(); XCTAssertTrue(app.buttons["Descartar"].firstMatch.leaves(within: patience))
        // Going away it still covers «Guardar».
        XCTAssertTrue(written.appears(within: patience)); XCTAssertTrue(find("plan-guardar").settles(within: patience))
        tap("plan-guardar"); XCTAssertTrue(written.leaves(within: patience)); tap("bloque-danza"); XCTAssertTrue(written.appears(within: patience))
        tap("cancelar"); XCTAssertTrue(written.leaves(within: patience), "nothing new, nothing to ask")
    }
    /// A day opens where it begins, and says who had to move.
    func testDaysOpenAtTheirStart() {
        launch(); find("horas").swipeUp(velocity: .fast); tap("dia-2026-12-24"); XCTAssertTrue(find("bloque-j1").settles(within: patience))
        let gift = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Cumpleaños de Marta'")).firstMatch; XCTAssertTrue(gift.appears(within: patience)); Thread.sleep(forTimeInterval: 0.6); XCTAssertTrue(gift.isHittable, "cumple"); picture("jueves")
        app.buttons["Preparar la presentación de Estudio"].firstMatch.tap(); XCTAssertTrue(listed("completar-c")); bar("Día")
        tap("hoy"); XCTAssertTrue(find("pausar").settles(within: patience))
        bar("Apuntar"); find("campo").typeText("Dentista a las 17"); wait("destino", "Llamar al gestor pasa a las 18:00"); over()
        // The day goes to what was written down: back to now before touching anything.
        XCTAssertTrue(find("bloque-gestor").settles(within: patience)); bar("Día"); XCTAssertTrue(find("terminar").settles(within: patience))
        tap("terminar"); tap("hueco-11:45"); tap("elegir-f"); down(to: "elegir-k2"); tap("elegir-k2"); tap("plan-guardar")
        // An hour, the usual length: it says what is in it and has its buttons without opening it.
        let made = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'accion-' AND label BEGINSWITH 'Empezar, Bloque de trabajo'")).firstMatch
        XCTAssertTrue(made.appears(within: patience)); made.tap(); XCTAssertTrue(find("pausar").appears(within: patience)); picture("una-hora"); tap("pausar"); picture("una-hora-pausa"); tap("terminar")
    }
    /// To tomorrow in one tap: it says where it lands and who made room, and comes back.
    func testToTomorrow() {
        launch(); tap("bloque-danza"); tap("ficha-Mañana"); title("Mañana a las 18:00. Trabajo de Arte pasa a las 19:30"); picture("a-manana")
        tap("deshacer"); wait("bloque-danza", "de 15:30 a 17:00")
    }
    /// What his life asks for goes before the list, with its button; undone, it asks again.
    /// His contacts' birthdays, made up here: offered at the end of the list, once; with a yes they are there, but for the one the calendar says already.
    func testContactsAreOfferedOnce() {
        let made = ["-contactos", "Marta Ruiz=12-24,Luis Vega=12-30"], again = made + ["-ahora", "2026-12-21T11:42:00", "-sinPermisos", "YES"], offer = find("contactos-pregunta"), luis = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Luis Vega cumple'")).firstMatch
        func end() { bar("Tareas"); for _ in 0..<8 where !offer.exists || !find("contactos-no").isHittable { app.swipeUp(velocity: .fast) } }
        func reopened() { app.terminate(); app.launchArguments = again; app.launch(); end(); XCTAssertFalse(offer.exists, "only once") }
        launch("ejemplo", made); end(); XCTAssertTrue(offer.exists); XCTAssertFalse(luis.exists); picture("contactos-pregunta"); tap("contactos-no"); XCTAssertTrue(offer.leaves(within: patience)); reopened()
        launch("ejemplo", made); end(); tap("contactos-si"); XCTAssertTrue(offer.leaves(within: patience)); for _ in 0..<8 where !luis.exists { app.swipeDown(velocity: .fast) }
        XCTAssertTrue(luis.appears(within: patience)); XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Marta Ruiz'")).firstMatch.exists, "Marta is there already"); picture("contactos-si"); reopened()
    }
    func testAnswerFromTheList() {
        launch(); bar("Tareas"); let gift = app.buttons["Apuntar el regalo"].firstMatch; XCTAssertTrue(gift.appears(within: patience)); picture("lista-franja")
        XCTAssertLessThan(gift.frame.maxY, find("tarea-k2").frame.minY, "before the tasks"); gift.tap(); XCTAssertTrue(gift.leaves(within: patience))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Comprar el regalo de Marta'")).firstMatch.appears(within: patience)); picture("lista-apuntado")
        tap("deshacer"); XCTAssertTrue(gift.appears(within: patience))
    }
    /// Typing fast loses nothing.
    func testFastTyping() {
        launch(); tap("bloque-danza"); tap("plan-nombre")
        let text = " con el informe de la semana y la lista de dudas para el profesor"
        find("plan-nombre").typeText(text); XCTAssertEqual(find("plan-nombre").value as? String, "Práctica 4 de Danza" + text)
        tap("plan-guardar"); wait("bloque-danza", "Práctica 4 de Danza" + text)
    }
    func testAddingToRunningBlockOnlyChecksSavedTasks() {
        launch(); bar("Tareas"); tap("tarea-b"); tap("ficha-añadir-al-bloque")
        down(to: "elegir-b"); wait("elegir-b", "Quitar "); tap("elegir-b"); down(to: "elegir-b"); wait("elegir-b", "Añadir ")
        tap("elegir-b"); tap("plan-guardar")
        XCTAssertTrue(find("plan-guardar").leaves(within: patience))
        // Full of tasks, its middle is a box to tick: it opens where it is empty.
        bar("Día"); XCTAssertTrue(find("bloque-pagos").settles(within: patience)); find("bloque-pagos").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.92)).tap(); down(to: "elegir-b"); wait("elegir-b", "Completar Revisar fotos del otoño")
        tap("ficha-Terminar"); bar("Tareas")
        XCTAssertTrue(find("tarea-b").appears(within: patience))
    }
    func testEditATask() {
        launch(); bar("Tareas"); picture("lista"); tap("tarea-c")
        wait("tarea-fecha", "El jueves"); due("Sin fecha", "ninguna"); due("Elegir día…", "Hoy"); XCTAssertTrue(app.datePickers.firstMatch.appears(within: patience)); picture("tarea-dia")
        // Another month from the wheels is not a day chosen yet: the calendar waits. A day is, and it goes.
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'selector de año'")).firstMatch.tap(); let month = app.pickerWheels.firstMatch; XCTAssertTrue(month.appears(within: patience))
        month.adjust(toPickerWheelValue: "Enero"); Thread.sleep(forTimeInterval: 0.6); XCTAssertTrue(app.datePickers.firstMatch.exists, "it closed before choosing the day"); picture("tarea-mes")
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'selector de año'")).firstMatch.tap(); XCTAssertTrue(month.leaves(within: patience))
        app.datePickers.buttons.matching(NSPredicate(format: "label CONTAINS[c] '14 de enero'")).firstMatch.tap(); XCTAssertTrue(app.datePickers.firstMatch.leaves(within: patience), "a day chosen, the calendar goes")
        due("Hoy", "Hoy"); XCTAssertFalse(app.datePickers.firstMatch.exists)
        tap("prioridad"); app.buttons["Alta"].firstMatch.tap(); wait("prioridad", "alta")
        find("tarea-titulo").tap(); find("tarea-titulo").typeText(" y ensayarla\n"); picture("tarea")
        tap("listo"); XCTAssertTrue(listed("tarea-c")); wait("tarea-c", "Preparar la presentación de Estudio y ensayarla, prioridad alta, Estudio, siguiente, hoy")
        tap("tarea-c"); tap("ficha-Borrar"); XCTAssertTrue(find("tarea-c").leaves(within: patience)); tap("deshacer"); XCTAssertTrue(listed("tarea-c")); app.swipeDown()
        tap("tarea-b"); tap("ficha-Poner hora"); title("¿Qué haces a las 13:00?"); XCTAssertTrue(find("elegir-b").isSelected)
        tap("plan-guardar"); XCTAssertTrue(find("plan-guardar").leaves(within: patience))
        bar("Día")
        let planned = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'bloque-' AND label CONTAINS 'de 13:00 a 14:00'")).firstMatch
        XCTAssertTrue(planned.settles(within: patience)); planned.tap()
        wait("elegir-b", "Quitar Revisar fotos del otoño")
    }
    /// From the menu of the date of a task's sheet.
    private func due(_ choice: String, _ said: String) { tap("tarea-fecha"); let b = app.buttons[choice].firstMatch; XCTAssertTrue(b.appears(within: patience), choice); b.tap(); wait("tarea-fecha", said) }
    /// Touch, write, and touch what is found: three steps from the day.
    func testSearch() {
        continueAfterFailure = true
        let field = app.searchFields.firstMatch
        func ready() { XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: patience), "ready to write") }
        launch(); picture("buscar-1-reposo"); bar("Buscar"); ready(); picture("buscar-2-abierta")
        field.typeText("estudio"); XCTAssertTrue(find("encontrado-j1").appears(within: patience)); XCTAssertTrue(find("tarea-g").appears(within: patience), "by its project"); picture("buscar-3-resultados")
        tap("tarea-c"); XCTAssertTrue(find("listo").appears(within: patience)); XCTAssertTrue(app.keyboards.firstMatch.leaves(within: patience), "only the sheet")
        tap("listo"); XCTAssertTrue(find("listo").leaves(within: patience)); XCTAssertFalse(app.keyboards.firstMatch.exists, "it is not asked for again")
        XCTAssertEqual(field.value as? String, "estudio")
        tap("encontrado-j1"); title("Jueves 24"); XCTAssertTrue(find("bloque-j1").appears(within: patience)); XCTAssertTrue(find("bloque-j1").isHittable)
        XCTAssertFalse(app.keyboards.firstMatch.exists); picture("buscar-4-dia")
        bar("Buscar"); XCTAssertEqual(field.value as? String, "estudio", "still there to open the next one"); ready()
        field.typeText(" zzz"); XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'zzz'")).firstMatch.appears(within: patience)); picture("buscar-5-nada")
        launch("ejemplo", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]); picture("buscar-6-grande-reposo"); bar("Buscar"); ready(); field.typeText("estudio\n")
        XCTAssertTrue(find("encontrado-x1").appears(within: patience)); picture("buscar-7-grande")
    }
    private func slide(_ id: String, right: Bool) {
        let row = find(id), y = row.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)); XCTAssertTrue(row.appears(within: patience), id)
        let left = y.withOffset(CGVector(dx: right ? 5 : -48, dy: 0)), end = y.withOffset(CGVector(dx: 310, dy: 0))
        (right ? left : end).press(forDuration: 0.02, thenDragTo: right ? end : left, withVelocity: .fast, thenHoldForDuration: 0)
    }
    /// Where each task stands, as on the Mac: the one under way with its time, what is for later folded, and its state from its sheet.
    func testTheBoardInOneHand() {
        launch("ejemplo", folded: true); bar("Tareas"); XCTAssertTrue(find("tareas-pausar").appears(within: patience)); wait("tarea-k2", "En curso"); XCTAssertTrue(find("tarea-b").exists); XCTAssertFalse(find("tarea-e").exists); picture("tablero-1")
        tap("tareas-pausar"); wait("tareas-pausar", "Seguir"); picture("tablero-2-pausa"); tap("tareas-pausar"); wait("tareas-pausar", "Pausar")
        launch(); bar("Tareas"); XCTAssertTrue(find("tarea-f").appears(within: patience)); app.swipeUp(); picture("tablero-3-mas-tarde")
        app.swipeDown(); tap("tarea-f"); wait("tarea-estado", "Siguiente"); picture("tablero-4-ficha"); tap("tarea-estado"); app.buttons["Más tarde…"].firstMatch.tap()
        tap("para-manana"); title("Mañana"); XCTAssertTrue(listed("tarea-f")); wait("tarea-f", "con fecha"); tap("deshacer"); app.swipeDown(velocity: .fast); wait("tarea-f", "siguiente")
    }
    /// What is done every day, in one gesture each.
    func testOneGesture() {
        launch(); bar("Tareas")
        slide("tarea-b", right: true); title("A En curso"); wait("tarea-b", "en curso"); tap("deshacer"); wait("tarea-b", "siguiente")
        slide("tarea-b", right: false); XCTAssertTrue(find("para-algun-dia").appears(within: patience)); picture("para-cuando"); tap("para-algun-dia"); title("Sin fecha"); XCTAssertTrue(listed("tarea-b")); wait("tarea-b", "sin fecha"); tap("deshacer"); app.swipeDown(velocity: .fast); app.swipeDown(velocity: .fast); wait("tarea-b", "siguiente")
        tap("completar-f"); title("Hecha"); tap("deshacer"); XCTAssertTrue(find("tarea-f").appears(within: patience))
        bar("Día"); Thread.sleep(forTimeInterval: 1); find("hueco-13:00").press(forDuration: 0.8); let half = app.buttons["30 min"].firstMatch
        // Only what fits in that hour is offered.
        XCTAssertTrue(half.appears(within: patience)); XCTAssertFalse(app.buttons["1 h 30"].exists); picture("hueco-mantener"); half.tap(); title("¿Qué haces a las 13:00?"); XCTAssertEqual(find("plan-dura").label, "30 min")
        tap("cancelar")
        find("horas").firstMatch.swipeLeft(velocity: .fast); title("Martes 22")
    }
    /// A block made a quarter of an hour long makes the hours of its day taller, and stays where it was; ending one leaves the day as it is.
    func testAShortBlockMakesRoomWhereItIs() {
        let block = find("bloque-danza"), next = find("bloque-gestor")
        func again(_ time: String, _ more: [String] = []) {
            app.launchArguments = more + ["-ahora", "2026-12-21T\(time):00", "-sinPermisos", "YES"]; app.terminate(); app.launch(); XCTAssertTrue(block.appears(within: patience)); Thread.sleep(forTimeInterval: 1)
        }
        func stretch(_ what: XCUIElement, _ points: CGFloat) {
            let edge = what.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.93)); edge.press(forDuration: 0.6, thenDragTo: edge.withOffset(CGVector(dx: 0, dy: points)), withVelocity: .slow, thenHoldForDuration: 0.3); Thread.sleep(forTimeInterval: 1.2)
        }
        // Away from the lower edge, where the day scrolls under the finger and the block grows by what it scrolls.
        func up() {
            for _ in 0..<6 where next.frame.maxY > 520 {
                let hold = find("horas").coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.8)), far = min(300, next.frame.maxY - 480)
                hold.press(forDuration: 0.05, thenDragTo: hold.withOffset(CGVector(dx: 0, dy: -far)), withVelocity: .slow, thenHoldForDuration: 0.3); Thread.sleep(forTimeInterval: 0.4)
            }
        }
        func hour() -> CGFloat { (next.frame.minY - block.frame.minY) / 2 } // Two hours apart.
        // With its only short block made an hour long, the day opens with hours as always.
        again("15:20", ["-datos", "ejemplo"]); let tall = hour(); up(); stretch(next, tall / 2); wait("bloque-gestor", "de 17:30 a 18:30")
        again("15:20"); let usual = hour(), top = block.frame.minY; XCTAssertLessThan(usual, tall - 6)
        stretch(block, -usual * 1.25); wait("bloque-danza", "de 15:30 a 15:45"); picture("corto")
        // What is touched of a quarter of an hour is taller than what is drawn: its middle is where it is, not its top.
        XCTAssertEqual((next.frame.minY - block.frame.midY) / 1.875, tall, accuracy: 3, "taller hours"); XCTAssertEqual(block.frame.midY, top + tall / 8, accuracy: 6, "the block he is looking at does not move")
        // Twenty minutes into its three hours, it is ended: short by accident, and nothing else moves.
        again("10:20", ["-datos", "ejemplo"]); up()
        stretch(next, tall / 2); wait("bloque-gestor", "de 17:30 a 18:30"); again("10:21"); let before = hour(); XCTAssertEqual(before, usual, accuracy: 1); tap("terminar"); Thread.sleep(forTimeInterval: 1); XCTAssertEqual(hour(), before, accuracy: 1, "ending a block leaves the day as it was")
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
        for _ in 0..<4 where block.frame.minY > 420 { away() }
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
        let sheet = XCUIApplication(bundleIdentifier: "local.angel.deepwork.ios.share"), save = sheet.buttons["guardar"].firstMatch, field = sheet.descendants(matching: .any)["campo"].firstMatch
        func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { safari.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)) }
        // Whatever is still coming up or going down: its place counts once it stops.
        func still(_ e: XCUIElement) -> CGRect {
            XCTAssertTrue(e.appears(within: 10), e.description); var place = CGRect.zero
            while place != e.frame { place = e.frame; Thread.sleep(forTimeInterval: 0.5) }
            return place
        }
        // Pulled down with something written, it is there when the same page is shared again.
        _ = still(save)
        for letter in ["l", "e", "e", "r"] { let key = still(sheet.keyboards.keys.matching(NSPredicate(format: "label ==[c] %@", letter)).firstMatch); at(key.midX, key.midY).tap() }
        XCTAssertTrue(field.soon(patience) { (field.value as? String)?.lowercased() == "leer" }, "\(field.value ?? "")"); let written = field.value as? String
        let top = still(save); at(safari.frame.midX, top.midY).press(forDuration: 0.05, thenDragTo: at(safari.frame.midX, safari.frame.maxY - 20))
        XCTAssertTrue(save.leaves(within: patience), "no se ha bajado")
        // What can be shared with is still up behind it.
        press(safari.cells["Deep Work"].firstMatch)
        let place = still(save); XCTAssertEqual(field.value as? String, written)
        at(place.midX, place.midY).tap()
        // Closed, the extension still answers for a while: what counts is Safari being there again.
        XCTAssertTrue(menu.soon(patience) { menu.exists && menu.isHittable })
        app.activate(); bar("Tareas")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Abrir ' AND label CONTAINS[c] ', leer'")).firstMatch.appears(within: patience))
    }
    /// The app open at midnight: today is the new day.
    func testMidnight() {
        app.launchArguments = ["-datos", "ejemplo", "-ahora", "2026-12-21T23:59:48", "-sinPermisos", "YES"]; app.launch()
        title("Lunes 21"); XCTAssertTrue(app.staticTexts["Martes 22"].firstMatch.appears(within: 20)); XCTAssertFalse(find("hoy").exists)
    }
    /// Not read, or nothing from the Mac yet: neither «Nada pendiente» nor a free day.
    /// What is due is completed from the day: one touch, and it can be undone.
    func testCompleteFromTheDay() {
        launch(); wait("vencen", "Revisar fotos del otoño"); picture("vence-1")
        tap("vence-hecha"); XCTAssertTrue(find("vencen").leaves(within: patience), "it was the only one"); picture("vence-2")
        XCTAssertTrue(app.staticTexts["Lunes 21"].firstMatch.exists, "still in the day"); tap("deshacer"); wait("vencen", "Revisar fotos del otoño")
        tap("vencen"); XCTAssertTrue(find("tarea-b").appears(within: patience), "the words still open the list")
    }
    /// Its circle keeps it at that very moment: closed while the row is still saying goodbye, it is done. From the three places that have one.
    func testCompletedAndClosedAtOnce() {
        continueAfterFailure = true
        for place in ["lista", "buscar", "dia"] {
            launch("ejemplo", ["-despedida", "60"]); let circle = place == "dia" ? "vence-hecha" : "completar-b"
            if place == "lista" { bar("Tareas") }
            if place == "buscar" { bar("Buscar"); XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: patience)); app.searchFields.firstMatch.typeText("otoño") }
            tap(circle); XCTAssertTrue(find("deshacer").appears(within: patience), place); XCTAssertTrue(find(circle).exists, "\(place): still there with its tick")
            app.terminate(); app.launchArguments = ["-ahora", "2026-12-21T11:42:00", "-sinPermisos", "YES"]; app.launch()
            bar("Tareas"); XCTAssertTrue(find("completar-f").appears(within: patience)); XCTAssertFalse(find("completar-b").exists, "\(place): it was kept")
        }
        // Taken back while it is still leaving: it is there, to do, and it can be completed again.
        launch("ejemplo", ["-despedida", "60"]); bar("Tareas"); tap("completar-b"); tap("deshacer"); XCTAssertTrue(find("deshacer").leaves(within: patience))
        tap("completar-b"); XCTAssertTrue(find("deshacer").appears(within: patience))
    }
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
    /// The day with the largest text, hour by hour: for looking at, no name may be cut.
    func testTheDayWithTheLargestText() {
        launch("ejemplo", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]); picture("letra-1")
        for n in 2...5 { app.swipeUp(velocity: .slow); Thread.sleep(forTimeInterval: 0.6); picture("letra-\(n)") }
        bar("Tareas"); for _ in 0..<8 where !find("completar-b").exists || !find("completar-b").isHittable { app.swipeUp(velocity: .slow) }
        tap("completar-b"); XCTAssertTrue(find("deshacer").appears(within: patience)); picture("letra-aviso")
    }
    func testEmptyAndLargestText() {
        launch("vacio", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        bar("Tareas"); title("Nada pendiente"); picture("vacio-grande")
        bar("Apuntar"); find("campo").typeText("Comprar pan"); XCTAssertTrue(find("destino").appears(within: patience)); XCTAssertTrue(find("destino").isHittable); picture("apuntar-grande"); over()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Comprar pan'")).firstMatch.appears(within: patience)); picture("lista-grande")
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tarea-' AND label CONTAINS 'Comprar pan'")).firstMatch.tap(); XCTAssertTrue(find("ficha-Poner hora").appears(within: patience)); picture("ficha-grande"); tap("listo")
        bar("Día"); picture("dia-grande")
    }

    /// What takes days: over them in the week, over the hours of each, and the list by what each thing is for.
    func testWhatTakesDays() {
        launch("planes"); picture("planes-1-hoy")
        tap("dia-2026-12-25"); XCTAssertTrue(app.staticTexts["Oporto"].firstMatch.appears(within: patience)); XCTAssertTrue(find("plan-hecha-p1").settles(within: patience)); picture("planes-2-dia")
        tap("plan-hecha-p1"); XCTAssertTrue(find("plan-hecha-p1").leaves(within: patience)); tap("deshacer"); XCTAssertTrue(find("plan-hecha-p1").appears(within: patience))
        tap("dia-2026-12-23"); XCTAssertTrue(app.staticTexts["Ana"].firstMatch.appears(within: patience))
        bar("Tareas"); XCTAssertTrue(listed("tarea-p2")); picture("planes-3-tareas")
        tap("tarea-p2"); tap("tarea-para"); app.buttons["Nada en concreto"].firstMatch.tap(); wait("tarea-para", "nada en concreto"); picture("planes-4-ficha"); tap("listo")
        bar("Día"); tap("dia-2026-12-25"); XCTAssertTrue(find("plan-hecha-p1").settles(within: patience)); XCTAssertFalse(find("plan-hecha-p2").exists)
    }

    /// Said whole: what he says is kept, and then each thing is in its place. Badly understood, it goes back to his words.
    func testSaidWhole() {
        launch("ejemplo", ["-entiende", "1.5", "-dicho", "Tengo que pensar lo de Lisboa porque me voy el jueves a una cena y no sé cómo ir ni si me quedo a dormir"])
        bar("Apuntar"); XCTAssertTrue(find("hablar").settles(within: patience)); picture("entero-1-micro")
        tap("hablar"); XCTAssertTrue(app.buttons["Terminar"].firstMatch.appears(within: patience)); Thread.sleep(forTimeInterval: 1.2); picture("entero-2-hablando")
        XCTAssertTrue(find("entendiendo").appears(within: patience)); picture("entero-3-leyendo")
        XCTAssertTrue(find("entendido-plan").appears(within: patience)); XCTAssertTrue(find("entendido-Cena en Alfama").exists); XCTAssertTrue(find("entendido-Cómo ir").exists); picture("entero-4-en-su-sitio")
        tap("deshacer-apuntado"); XCTAssertTrue(find("entendido-plan").leaves(within: patience)); XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Tengo que pensar lo de Lisboa'")).firstMatch.appears(within: patience))
        tap("apuntar-cerrar")
    }

    /// With the sheet closed before it is read, it is put in its places all the same. Typed, the same as said.
    func testSaidWholeAndGone() {
        launch("ejemplo", ["-entiende", "2"]); bar("Apuntar"); XCTAssertTrue(find("campo").appears(within: patience))
        find("campo").typeText("Me voy a Lisboa el jueves a una cena y no sé cómo ir ni tampoco si me quedo a dormir\n\n")
        XCTAssertTrue(app.staticTexts["Lisboa, 3 cosas"].firstMatch.appears(within: patience)); tap("dia-2026-12-24"); XCTAssertTrue(app.staticTexts["Lisboa"].firstMatch.appears(within: patience)); picture("entero-5-su-dia")
    }
}
