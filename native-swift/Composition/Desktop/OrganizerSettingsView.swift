import AppKit
import CaptureAdapter

/// Ajustes › General: the connections (Todoist and Notion tokens, and «Conectar Notion» for a new database). Calendars
/// have their own tab. Tokens are written only when Ángel presses «Guardar» next to the field he typed in; Notion is
/// read only on «Comprobar» and changed only on «Crear la propiedad «Deep Work id»».
final class OrganizerSettingsView: NSView, NSTextFieldDelegate {
    struct Values {
        var notionWorkspaces: [String]
        /// «Las tareas nuevas van a»: (destination id, label) and the one in use.
        var destinations: [(id: String, label: String)] = []
        var destination: String?
        /// Why Reminders is not usable (no access yet or refused), shown under the connections; nil when it is.
        var remindersNote: String?
        /// «Guardar también lo que tengo delante»; nil hides it.
        var frontPermits: (any FrontPermitting)?
    }
    private(set) var frontRows: [FrontPermitRow] = []
    var onChooseDestination: (String) -> Void = { _ in }
    let destination = NSPopUpButton(frame: .zero, pullsDown: false)
    var onSaveTodoist: (String) -> String = { _ in "" }
    var onSaveNotion: (String, String) -> String = { _, _ in "" }

    let todoist = NSSecureTextField()
    let todoistSave = NSButton(title: "Guardar", target: nil, action: nil)
    var notion: [(workspace: String, field: NSSecureTextField, save: NSButton)] = []
    let status = NSTextField(wrappingLabelWithString: "")
    /// «Conectar Notion»: workspace name, integration token and the database link or id.
    let notionName = NSTextField(), notionToken = NSSecureTextField(), notionLink = NSTextField()
    let notionCheck = NSButton(title: "Comprobar", target: nil, action: nil)
    let notionResult = NSTextField(wrappingLabelWithString: OrganizerNotionSetup.hint)
    let notionCreate = NSButton(title: "Crear la propiedad «Deep Work id»", target: nil, action: nil)
    /// «Ver propiedades»: the mapping of the checked database, folded away until asked for.
    let notionMore = NSButton(title: "Ver propiedades", target: nil, action: nil)
    private(set) var notionDetails: String?
    private var notionSummary = ""
    let notionSave = NSButton(title: "Guardar", target: nil, action: nil)
    /// The step in flight («Comprobar», «Crear…», «Guardar»); nil when idle.
    private(set) var working: Task<Void, Never>?
    /// Every edit of a Notion field counts: an answer that started before the last one is discarded.
    private(set) var edits = 0
    var setup: OrganizerNotionSetup?
    /// The name stays in its field once its connection is saved; while that is being done there is nothing to warn about.
    private var savedName = "", saving = false
    /// Something typed that only «Guardar» keeps. It has keys: it is told, never saved by itself.
    var unsaved: Bool {
        let connecting = !saving && (notionName.stringValue != savedName || !notionToken.stringValue.isEmpty || !notionLink.stringValue.isEmpty)
        return connecting || ([todoist] + notion.map(\.field)).contains { !$0.stringValue.isEmpty }
    }
    private let notionActions = SettingsActions()
    /// «Ver propiedades» under the result, at its left edge (never squeezed beside the action buttons).
    private let notionMoreRow = SettingsActions(leading: true)
    private var labels: [NSTextField] = []
    private var handlers: [SettingsHandler] = []
    /// The rows, top-down, of the one column («Conexiones»).
    private var columns: [[(NSView, CGFloat)]] = [[]]
    private var current = 0
    private let values: Values
    static let columnWidth: CGFloat = 400

    init(values: Values) {
        self.values = values
        super.init(frame: .zero)
        title("Conexiones")
        if values.destinations.count > 1 {
            heading("Las tareas nuevas van a")
            destination.addItems(withTitles: values.destinations.map(\.label))
            if let index = values.destinations.firstIndex(where: { $0.id == values.destination }) { destination.selectItem(at: index) }
            destination.controlSize = .small; destination.font = .systemFont(ofSize: 12)
            destination.setAccessibilityLabel("Las tareas nuevas van a")
            let handler = SettingsHandler { [weak self] in
                guard let self, values.destinations.indices.contains(destination.indexOfSelectedItem) else { return }
                onChooseDestination(values.destinations[destination.indexOfSelectedItem].id)
                show("Las tareas nuevas van a " + values.destinations[destination.indexOfSelectedItem].label + ".")
            }
            handlers.append(handler); destination.target = handler; destination.action = #selector(SettingsHandler.clicked)
            add(destination, height: 24)
        }
        if let permits = values.frontPermits {
            heading("Guardar también lo que tengo delante")
            note("La página, el correo o el archivo va con la tarea al apuntarla con ⌥Espacio. Nunca una ventana privada.")
            for source in permits.sources() {
                let row = FrontPermitRow(source, permits: permits)
                frontRows.append(row); add(row, height: FrontPermitRow.height(source))
            }
            NotificationCenter.default.addObserver(self, selector: #selector(refreshPermits), name: NSApplication.didBecomeActiveNotification, object: nil)
            refreshPermits()
        }
        if let note = values.remindersNote { heading("Recordatorios"); self.note(note) }
        heading("Todoist")
        field(todoist, placeholder: "Token de la API de Todoist", label: "Token de Todoist")
        button(todoistSave, label: "Guardar el token de Todoist") { [weak self] in
            guard let self, !todoist.stringValue.isEmpty else { return }
            show(onSaveTodoist(todoist.stringValue)); todoist.stringValue = ""
        }
        heading("Notion")
        if values.notionWorkspaces.isEmpty {
            note("Notion: sin configurar. Conecta abajo una base de datos con una integración interna de Notion.")
        }
        for workspace in values.notionWorkspaces {
            let input = NSSecureTextField(), save = NSButton(title: "Guardar", target: nil, action: nil)
            field(input, placeholder: "Token de Notion · \(workspace)", label: "Token de Notion de \(workspace)")
            button(save, label: "Guardar el token de Notion de \(workspace)") { [weak self, weak input] in
                guard let self, let input, !input.stringValue.isEmpty else { return }
                show(onSaveNotion(workspace, input.stringValue)); input.stringValue = ""
            }
            notion.append((workspace, input, save))
        }
        if !values.notionWorkspaces.isEmpty { heading("Conectar otra base de Notion") }
        field(notionName, placeholder: "Nombre corto del espacio, p. ej. Personal", label: "Nombre del espacio de Notion")
        field(notionToken, placeholder: "Token de la integración (ntn_…)", label: "Token de la integración de Notion")
        field(notionLink, placeholder: "Enlace de la base de datos o su id", label: "Enlace o id de la base de Notion")
        button(notionCheck, label: "Comprobar la base de Notion") { [weak self] in
            guard let self else { return }
            let (name, token, link) = (notionName.stringValue, notionToken.stringValue, notionLink.stringValue)
            run("Leyendo la base en Notion…") { await $0.check(workspace: name, token: token, link: link) }
        }
        // Return in the link field is «Comprobar»; leaving the field sends nothing.
        notionLink.target = notionCheck.target; notionLink.action = notionCheck.action
        (notionLink.cell as? NSTextFieldCell)?.sendsActionOnEndEditing = false
        for input in [notionName, notionToken, notionLink] { input.delegate = self }
        notionResult.font = .systemFont(ofSize: 11); notionResult.textColor = .secondaryLabelColor
        notionResult.maximumNumberOfLines = 0
        notionResult.setAccessibilityLabel(OrganizerNotionSetup.hint)
        labels.append(notionResult); add(notionResult, height: 70)
        add(notionMoreRow, height: 18)
        notionMore.bezelStyle = .inline; notionMore.controlSize = .small; notionMore.setButtonType(.pushOnPushOff)
        notionMore.setAccessibilityLabel("Ver cómo se lee cada propiedad de la base"); notionMore.isHidden = true
        notionMoreRow.addSubview(notionMore)
        connect(notionMore) { [weak self] in self?.toggleDetails() }
        for (control, label) in [(notionCreate, "Crear la propiedad «Deep Work id» en la base de Notion"), (notionSave, "Guardar la conexión con Notion")] {
            control.bezelStyle = .rounded; control.controlSize = .small; control.setAccessibilityLabel(label)
            notionActions.addSubview(control)
        }
        connect(notionCreate) { [weak self] in
            guard let self else { return }
            let (name, token, link) = (notionName.stringValue, notionToken.stringValue, notionLink.stringValue)
            run("Creando «Deep Work id» en Notion…") { await $0.createDeepWorkID(workspace: name, token: token, link: link) }
        }
        connect(notionSave) { [weak self] in
            guard let self else { return }
            let (name, token, link) = (notionName.stringValue, notionToken.stringValue, notionLink.stringValue)
            run("Guardando…") { [weak self] in
                self?.saving = true; defer { self?.saving = false }
                return await $0.save(workspace: name, token: token, link: link)
            }
        }
        notionCreate.isHidden = true; notionSave.isEnabled = false
        add(notionActions, height: 22)
        status.font = .systemFont(ofSize: 11); status.textColor = .secondaryLabelColor
        addSubview(status)
        frame.size = NSSize(width: Self.columnWidth, height: contentHeight + 44)
        fitNotionResult()
        // Tab goes down the column as it reads; hidden or disabled controls are skipped by AppKit.
        let order: [NSView] = (values.destinations.count > 1 ? [destination] : []) + frontRows.map(\.button) + [todoist, todoistSave] + notion.flatMap { [$0.field, $0.save] as [NSView] }
            + [notionName, notionToken, notionLink, notionCheck, notionMore, notionCreate, notionSave]
        for (index, view) in order.enumerated() { view.nextKeyView = order[(index + 1) % order.count] }
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    /// On opening and on coming back from System Settings or from opening the app that was closed.
    @objc private func refreshPermits() { for row in frontRows { Task { await row.refresh() } } }

    func show(_ message: String) { status.stringValue = message; status.setAccessibilityLabel(message) }

    /// Shows what a «Conectar Notion» step found and which buttons it leaves usable.
    func show(_ report: OrganizerNotionSetup.Report) {
        notionResult.stringValue = report.text; notionResult.setAccessibilityLabel(report.text)
        notionSummary = report.text; notionDetails = report.details
        fitNotionResult()
        notionMore.isHidden = report.details == nil; notionMore.state = .off; notionMore.title = "Ver propiedades"
        notionMoreRow.needsLayout = true
        notionSave.isEnabled = report.canSave
        notionCreate.isHidden = !report.canCreate
        if report.saved { notionToken.stringValue = ""; notionLink.stringValue = ""; savedName = notionName.stringValue }
        notionActions.needsLayout = true
        NSAccessibility.post(element: notionResult, notification: .announcementRequested,
                             userInfo: [.announcement: report.text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    /// One step at a time; the buttons wait while Notion answers.
    private func run(_ progress: String, _ step: @escaping @MainActor (OrganizerNotionSetup) async -> OrganizerNotionSetup.Report) {
        guard working == nil, let setup else { return }
        notionResult.stringValue = progress
        for control in [notionCheck, notionCreate, notionSave] { control.isEnabled = false }
        let started = edits
        working = Task { @MainActor [weak self] in
            let report = await step(setup)
            guard let self else { return }
            notionCheck.isEnabled = true; notionCreate.isEnabled = true
            working = nil
            // A field changed while Notion answered: that answer is about other data, so it enables nothing.
            if edits != started {
                setup.invalidate()
                show(OrganizerNotionSetup.Report(text: "Cambiaste los datos mientras se comprobaba: vuelve a pulsar «Comprobar»."))
                return
            }
            show(report)
        }
    }

    /// Editing a field after «Comprobar» means the result no longer applies: «Guardar» waits for a new check.
    func controlTextDidChange(_ notification: Notification) {
        edits += 1
        guard let setup, setup.checked != nil, working == nil else { return }
        setup.invalidate()
        show(OrganizerNotionSetup.Report(text: "Cambiaste los datos: vuelve a pulsar «Comprobar»."))
    }

    static let gutter: CGFloat = 1
    private var contentHeight: CGFloat { place(apply: false) }
    private func add(_ view: NSView, height: CGFloat) { columns[current].append((view, height)); addSubview(view) }
    private func title(_ text: String) {
        let label = NSTextField(labelWithString: text); label.font = .systemFont(ofSize: 15, weight: .semibold)
        labels.append(label); add(label, height: 24)
    }
    private func heading(_ text: String) {
        let label = NSTextField(labelWithString: text); label.font = .systemFont(ofSize: 12, weight: .semibold)
        label.textColor = .secondaryLabelColor
        labels.append(label); add(label, height: 18)
    }
    private func note(_ text: String) {
        let label = NSTextField(wrappingLabelWithString: text); label.font = .systemFont(ofSize: 11); label.textColor = .secondaryLabelColor
        labels.append(label); add(label, height: 30)
    }
    private func field(_ input: NSTextField, placeholder: String, label: String, height: CGFloat = 22) {
        input.placeholderString = placeholder; input.setAccessibilityLabel(label); input.font = .systemFont(ofSize: 12)
        add(input, height: height)
    }
    private func button(_ button: NSButton, label: String, action: @escaping () -> Void) {
        connect(button, action)
        button.bezelStyle = .rounded; button.controlSize = .small; button.setAccessibilityLabel(label)
        add(button, height: 22)
    }
    func toggleDetails() {
        guard let details = notionDetails else { return }
        let open = notionMore.state == .on
        notionMore.title = open ? "Ocultar propiedades" : "Ver propiedades"
        let text = open ? notionSummary + "\n" + details : notionSummary
        notionResult.stringValue = text; notionResult.setAccessibilityLabel(text)
        fitNotionResult()
        notionMoreRow.needsLayout = true
    }

    /// The result takes the height of its text (folded or with «Ver propiedades» open), and the view grows with it.
    func fitNotionResult() {
        let width = Self.columnWidth - 48
        let needed = ceil(notionResult.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: 10_000)).height ?? 34)
        let height = max(34, needed)
        for (column, rows) in columns.enumerated() {
            guard let index = rows.firstIndex(where: { $0.0 === notionResult }), rows[index].1 != height else { continue }
            columns[column][index].1 = height
            frame.size.height = contentHeight + 44
            needsLayout = true
        }
    }

    private func connect(_ button: NSButton, _ action: @escaping () -> Void) {
        let handler = SettingsHandler(action); handlers.append(handler)
        button.target = handler; button.action = #selector(SettingsHandler.clicked)
    }

    override func layout() {
        super.layout()
        let height = place(apply: true)
        // What the last «Guardar» did, under the column.
        status.frame = NSRect(x: 24, y: height + 8, width: bounds.width - 48, height: 32)
    }
    /// Lays the two columns out top-down (or only measures them) and returns the taller one's height.
    @discardableResult private func place(apply: Bool) -> CGFloat {
        var bottom: CGFloat = 0
        for (column, rows) in columns.enumerated() {
            let x = CGFloat(column) * (Self.columnWidth + Self.gutter) + 24, width = Self.columnWidth - 48
            var y: CGFloat = 20, frames: [NSRect] = []
            for (index, (view, height)) in rows.enumerated() {
                // A «Guardar» button sits at the right end of the field row above it.
                if let button = view as? NSButton, index > 0 {
                    let field = rows[index - 1].0, above = frames[index - 1]
                    button.sizeToFit()
                    let frame = NSRect(origin: NSPoint(x: x + width - button.frame.width, y: above.minY), size: button.frame.size)
                    if apply { field.frame.size.width = width - button.frame.width - 8 }
                    frames.append(frame); if apply { button.frame = frame }
                    continue
                }
                // A section heading after the column title leaves a little more air above it.
                let gap: CGFloat = index > 1 && labels.contains(where: { $0 === view && $0.font?.pointSize == 12 }) ? 8 : 0
                let frame = NSRect(x: x, y: y + gap, width: width, height: height)
                frames.append(frame); if apply { view.frame = frame }
                y = frame.maxY + 6
            }
            bottom = max(bottom, y)
        }
        return bottom
    }

}

/// A row of buttons at the right end of the column («Crear la propiedad…», «Guardar»); hidden ones take no room.
final class SettingsActions: NSView {
    /// Buttons from the left edge instead of the right.
    let leading: Bool
    init(leading: Bool = false) { self.leading = leading; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func layout() {
        super.layout()
        if leading {
            var x: CGFloat = 0
            for button in subviews.compactMap({ $0 as? NSButton }) where !button.isHidden {
                button.sizeToFit()
                button.frame = NSRect(x: x, y: 0, width: min(button.frame.width, bounds.width - x), height: button.frame.height)
                x += button.frame.width + 8
            }
            return
        }
        var x = bounds.width
        for button in subviews.compactMap({ $0 as? NSButton }).reversed() where !button.isHidden {
            button.sizeToFit()
            x -= button.frame.width
            button.frame = NSRect(x: x, y: 0, width: button.frame.width, height: button.frame.height)
            x -= 8
        }
    }
}

final class SettingsHandler: NSObject {
    let action: () -> Void
    init(_ action: @escaping () -> Void) { self.action = action }
    @objc func clicked() { action() }
}

extension DesktopOrganizer {
    /// Under «Conectado · acceso completo» in Ajustes › Calendario: what Google receives (ORGANIZER-FEATURES «Calendario»).
    static let calendarNote = "Google recibe solo los bloques que creas o confirmas. Si la sincronización de Todoist con Google está activa, "
        + "verás cada tarea dos veces en el móvil: desactívala en Todoist › Ajustes › Calendario."

    /// Ajustes › General: connections.
    func settingsView() -> OrganizerSettingsView {
        let view = OrganizerSettingsView(values: .init(notionWorkspaces: services.notionWorkspaces,
            destinations: services.destinations.map { (Self.destinationID($0.origin), $0.label) },
            destination: services.createIn.map { Self.destinationID($0.origin) },
            remindersNote: services.remindersStatus(), frontPermits: services.frontPermits))
        view.onChooseDestination = { [weak self] in self?.chooseDestination($0) }
        view.setup = notionSetup()
        let save = services.saveToken
        view.onSaveTodoist = { token in
            do { try save(.todoist, token); return "Token de Todoist guardado en el llavero. Se conecta al volver a abrir Deep Work." }
            catch { return "No se pudo guardar el token de Todoist en el llavero." }
        }
        view.onSaveNotion = { workspace, token in
            do { try save(.notion(workspace: workspace), token); return "Token de Notion (\(workspace)) guardado. Se conecta al volver a abrir Deep Work." }
            catch { return "No se pudo guardar el token de Notion en el llavero." }
        }
        return view
    }
}
