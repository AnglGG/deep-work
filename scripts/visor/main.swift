import AppKit
@testable import AppShell
@testable import CaptureUI
@testable import DesktopComposition
@testable import PlannerUI
@testable import TasksUI

// The app as it looks on a screen, with invented data: `scripts/visor/run.sh` opens it on GitHub's Mac and photographs each scene.
// Anywhere else it shows nothing: it composes the app hidden, says whether the scenes find what they touch, and ends.
let visible = ProcessInfo.processInfo.environment["CI"] == "true"

@MainActor final class Visor {
    let sample: Sample, camera: Camera
    private var panel: CapturePanel?
    var organizer: DesktopOrganizer { sample.organizer }
    var window: NSWindow { sample.launch.window.window }
    var planner: PlannerView { organizer.screen.planner }
    var column: TaskColumnView { organizer.screen.column }
    init(_ sample: Sample, _ camera: Camera) {
        self.sample = sample; self.camera = camera
        organizer.presentCapture = { [unowned self] content in
            let panel = panel ?? CapturePanel(content: content)
            self.panel = panel; panel.present(on: window.screen)
        }
    }
    /// The window with room around it, where its shadow and its popovers fall.
    func photo(_ name: String) async { await camera.take(name, window.frame.insetBy(dx: -40, dy: -40).intersection(window.screen?.frame ?? .infinite)) }
    func notchPhoto(_ name: String) async {
        let screen = window.screen!.frame
        await camera.take(name, NSRect(x: screen.midX - 420, y: screen.maxY - 460, width: 840, height: 460))
    }
    func block(_ title: String) -> PlannerItemView? { planner.state.items.first { $0.title == title }.flatMap { planner.grid.itemViews[$0.id] } }
    func on(_ title: String, _ x: CGFloat = 0.3, _ y: CGFloat = 0.5) -> NSPoint { block(title).map { Hand.screen($0, x, y) } ?? { print("no está el bloque «\(title)»"); return .zero }() }
    func rows(_ view: NSView) -> [TaskRowView] { ((view as? TaskRowView).map { [$0] } ?? []) + view.subviews.flatMap(rows) }
    func row(_ title: String, _ x: CGFloat = 0.4, _ y: CGFloat = 0.4) -> NSPoint {
        rows(column).first { $0.accessibilityLabel()?.contains(title) == true }.map { Hand.screen($0, x, y) } ?? { print("no está la tarea «\(title)»"); return .zero }()
    }
    func corner() async { await Hand.move(NSPoint(x: window.frame.maxX - 300, y: window.frame.maxY - 20)) }
    func escape() async { await Hand.key(53); await corner() }

    /// Every scene starts from the day at rest and says what it leaves open.
    lazy var scenes: [(String, () async -> Void)] = [
        ("abrir", { [self] in await photo("abrir") }),
        ("teclado", { [self] in
            for step in 1...4 { await Hand.key(48); await photo("teclado-\(step)") }
            window.makeFirstResponder(nil)
        }),
        ("empezar", { [self] in
            if let block = block("Conectar pagos") { planner.onStart(block.item.id) }
            await wait(1); await corner(); await photo("en-marcha")
        }),
        ("fila", { [self] in await Hand.move(row("Revisar la campaña")); await photo("fila-puntero"); await Hand.click(row("Revisar la campaña")); await photo("tarea-ficha"); await escape() }),
        ("menu", { [self] in await Hand.context(row("Revisar la campaña")); await photo("tarea-menu"); await escape() }),
        ("bloque", { [self] in await Hand.move(on("Práctica 4 de Redes")); await photo("bloque-puntero"); await Hand.click(on("Práctica 4 de Redes")); await photo("bloque-ficha") }),
        ("editor", { [self] in await Hand.key(14, .maskCommand); await photo("bloque-editor"); await escape() }),
        ("bloque-menu", { [self] in await Hand.context(on("Llamar al gestor")); await photo("bloque-menu"); await escape() }),
        ("reunion", { [self] in await Hand.click(on("Reunión diaria")); await photo("reunion-ficha"); await escape() }),
        ("mover", { [self] in
            let from = on("Llamar al gestor"), to = NSPoint(x: from.x, y: from.y - 60)
            await Hand.drag(from, to); await photo("mover"); await Hand.drop(to); await photo("aviso-deshacer")
            await Hand.key(6, .maskCommand); await corner()
        }),
        ("hueco", { [self] in
            if let gap = planner.state.slot(after: sample.at(13)) { organizer.startPicking(gap) }
            await wait(0.8); await photo("elegir-tarea"); organizer.stopPicking(); await wait(0.6)
        }),
        ("captura", { [self] in
            organizer.openCapture()
            // The way in, frame by frame: nothing false on the way.
            for frame in 1...4 { await photo("captura-entra-\(frame)") }
            await wait(0.8); await photo("captura-vacia")
            await Hand.click(Hand.screen(organizer.capture.priorityChip, 0.5, 0.5)); await photo("captura-prioridad"); await Hand.key(53)
            await Hand.type("Llamar a Marta mañana a las 10"); await photo("captura-escrita"); await Hand.key(53); await Hand.key(53)
        }),
        ("semana", { [self] in await Hand.key(19, .maskCommand); await photo("tres-dias"); await Hand.key(20, .maskCommand); await photo("semana"); await Hand.key(18, .maskCommand) }),
        ("ajustes", { [self] in await Hand.key(43, .maskCommand); await wait(0.6); await photo("ajustes"); await escape() }),
        ("notch", { [self] in
            sample.notch.view.state.hover(true); sample.notch.view.geometryChanged(); await wait(1); await notchPhoto("notch-abierto")
            if let extend = sample.notch.view.buttons["extend"] { let at = Hand.screen(extend, 0.5, 0.5); await Hand.drag(at, at); await notchPhoto("notch-pulsado"); await Hand.drop(NSPoint(x: at.x, y: at.y - 200)) }
            sample.notch.view.state.hover(false); sample.notch.view.geometryChanged(); await wait(0.6); await notchPhoto("notch-cerrado")
        }),
        ("enlace", { [self] in
            // The task of the running block, which stays in the list: the keyboard on it borders the task and tints the block.
            guard let task = organizer.tasks.items.first(where: { $0.title == "Conectar pagos" }), let at = sample.calendar.events.firstIndex(where: { $0.title == task.title }) else { return }
            sample.calendar.events[at].url = OrganizerPlan.taskURL + "//" + task.id
            organizer.render(); await wait(0.5)
            if organizer.openSession == nil, let block = block(task.title) { planner.onStart(block.item.id); await wait(1) }
            column.focusRow(task.id); await wait(0.5); await photo("tarea-y-su-bloque")
        }),
        ("p-dia", { [self] in await corner(); await photo("p-dia") }),
        ("p-semana", { [self] in await Hand.key(20, .maskCommand); await corner(); await photo("p-semana") }),
        ("p-apuntar", { [self] in
            organizer.openCapture(); await wait(1); await Hand.type("Solicitar el puesto en la sede de Valencia el lunes"); await wait(0.5); await photo("p-apuntar")
        }),
        ("p-completar", { [self] in await Hand.click(row("Call doctor", 0.05, 0.3)); await corner(); await photo("p-completar") }),
        ("p-planificar", { [self] in
            let grid = planner.grid, y = grid.geometry.y(hour: 14.75), to = grid.window!.convertPoint(toScreen: grid.convert(NSPoint(x: grid.bounds.midX, y: y), to: nil))
            await Hand.drag(row("Call doctor"), to); await photo("p-planificar"); await Hand.drop(to); await wait(0.8); await photo("p-planificar-soltado")
        }),
        ("estrecha", { [self] in
            let before = window.frame
            window.setContentSize(NSSize(width: 960, height: 600)); await wait(0.6); await photo("estrecha"); window.setFrame(before, display: true)
        }),
    ]

    /// Hidden, before asking GitHub for a machine: the app starts and the sample is all there.
    func rehearse() async {
        sample.launch.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        await wait(2); window.contentView?.layoutSubtreeIfNeeded()
        let blocks = ["Correos de la tienda", "Reunión diaria", "Conectar pagos", "Práctica 4 de Redes", "Llamar al gestor"].filter { block($0) == nil }
        let found = rows(column).compactMap { $0.accessibilityLabel() }
        print("ensayo: faltan bloques \(blocks), filas \(found), ventanas a la vista \(NSApp.windows.filter(\.isVisible).count)")
        exit(blocks.isEmpty && found.contains { $0.contains("Revisar la campaña") } ? 0 : 1)
    }
    func run(_ only: [String]) async {
        NSApp.activate(ignoringOtherApps: true); NSApp.hideOtherApplications(nil)
        await wait(3)
        let screen = window.screen ?? NSScreen.screens[0]
        // Over a picture, glass and shadows can be seen.
        if let picture = try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: "/System/Library/Desktop Pictures"), includingPropertiesForKeys: nil).filter({ $0.pathExtension == "heic" }).min(by: { $0.path < $1.path }) {
            try? NSWorkspace.shared.setDesktopImageURL(picture, for: screen)
        }
        window.setContentSize(NSSize(width: min(1440, screen.visibleFrame.width - 80), height: min(900, screen.visibleFrame.height - 80))); window.center()
        await wait(1.5)
        print("pantalla \(screen.frame) ×\(screen.backingScaleFactor), activa \(NSApp.isActive), clave \(window.isKeyWindow), eventos \(CGPreflightPostEventAccess()), foco \(String(describing: window.firstResponder.map { type(of: $0) }))")
        for (name, scene) in scenes where only.isEmpty || only.contains(name) { print("· \(name)"); fflush(stdout); await scene() }
        exit(0)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(visible ? .regular : .prohibited)
var visor: Visor?
MainActor.assumeIsolated {
    do {
        let sample = try Sample(FileManager.default.temporaryDirectory.appendingPathComponent("visor-\(UUID().uuidString)"), visible: visible)
        let output = URL(fileURLWithPath: ProcessInfo.processInfo.environment["VISOR_OUT"] ?? NSTemporaryDirectory(), isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        visor = Visor(sample, Camera(folder: output)); if visible { app.delegate = sample.launch }
    } catch { print("no arranca: \(error)"); exit(1) }
    let only = (ProcessInfo.processInfo.environment["VISOR_SCENES"] ?? "").split(separator: ",").map(String.init)
    Task { @MainActor in if visible { await visor!.run(only) } else { await visor!.rehearse() } }
}
app.run()
