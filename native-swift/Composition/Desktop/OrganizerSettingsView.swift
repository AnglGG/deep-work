import AppKit
import ActivityDomain

/// «Ajustes» of the organizer, in the shell's settings popover: the calendar chooser on the left (Google access and
/// calendars), and on the right the origin tokens, the close-day time and the MCP command. Tokens are written only
/// when Ángel presses «Guardar» next to the field he typed in.
final class OrganizerSettingsView: NSView {
    struct Values {
        var notionWorkspaces: [String]
        var closeDayTime: String
        /// «TikTok, Instagram, …» (Ajustes › Distracciones).
        var distractions: String = DistractionList.standard.text
        /// «T3 Code, Xcode, …» (Ajustes › Trabajo: the calendar's activity strip).
        var work: String = WorkList.standard.text
        /// The full `claude mcp add …` command, and the token it carries (masked on screen).
        var mcp: (command: String, token: String)?
        var mcpProblem: String?
    }
    var onSaveTodoist: (String) -> String = { _ in "" }
    var onSaveNotion: (String, String) -> String = { _, _ in "" }
    var onSaveCloseDay: (String) -> String = { _ in "" }
    var onSaveDistractions: (String) -> String = { _ in "" }
    var onSaveWork: (String) -> String = { _ in "" }
    var onCopy: (String) -> Void = { _ in }

    let calendar: NSView
    let todoist = NSSecureTextField()
    let todoistSave = NSButton(title: "Guardar", target: nil, action: nil)
    var notion: [(workspace: String, field: NSSecureTextField, save: NSButton)] = []
    let closeDay = NSTextField()
    let closeDaySave = NSButton(title: "Guardar", target: nil, action: nil)
    let distractions = NSTextField()
    let distractionsSave = NSButton(title: "Guardar", target: nil, action: nil)
    let work = NSTextField()
    let workSave = NSButton(title: "Guardar", target: nil, action: nil)
    let mcpCommand = NSTextField(wrappingLabelWithString: "")
    let copy = NSButton(title: "Copiar", target: nil, action: nil)
    let status = NSTextField(wrappingLabelWithString: "")
    private var labels: [NSTextField] = []
    private var handlers: [SettingsHandler] = []
    private var rows: [(NSView, CGFloat)] = []
    private let values: Values
    static let columnWidth: CGFloat = 330

    init(calendar: NSView, values: Values) {
        self.calendar = calendar; self.values = values
        super.init(frame: .zero)
        addSubview(calendar)
        heading("Todoist")
        field(todoist, placeholder: "Token de la API de Todoist", label: "Token de Todoist")
        button(todoistSave, label: "Guardar el token de Todoist") { [weak self] in
            guard let self, !todoist.stringValue.isEmpty else { return }
            show(onSaveTodoist(todoist.stringValue)); todoist.stringValue = ""
        }
        heading("Notion")
        if values.notionWorkspaces.isEmpty {
            note("Notion: sin configurar. Falta ~/.config/deep-work/organizer.json con sus bases de datos.")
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
        heading("Cerrar el día")
        field(closeDay, placeholder: "20:00", label: "Hora de cerrar el día")
        closeDay.stringValue = values.closeDayTime
        button(closeDaySave, label: "Guardar la hora de cerrar el día") { [weak self] in
            guard let self else { return }
            show(onSaveCloseDay(closeDay.stringValue))
        }
        heading("Distracciones en bloques profundos")
        field(distractions, placeholder: "TikTok, Instagram, com.ejemplo.app", label: "Apps que cuentan como distracción", height: 50)
        distractions.cell?.wraps = true; distractions.cell?.isScrollable = false
        distractions.stringValue = values.distractions
        button(distractionsSave, label: "Guardar la lista de distracciones") { [weak self] in
            guard let self else { return }
            show(onSaveDistractions(distractions.stringValue))
        }
        heading("Trabajo en el calendario")
        field(work, placeholder: "T3 Code, Xcode, com.ejemplo.app", label: "Apps que cuentan como trabajo", height: 112)
        work.cell?.wraps = true; work.cell?.isScrollable = false
        work.stringValue = values.work
        button(workSave, label: "Guardar la lista de trabajo") { [weak self] in
            guard let self else { return }
            show(onSaveWork(work.stringValue))
        }
        note("Solo apps: las webs del navegador del Mac no se ven. El iPhone llega con retraso.")
        heading("MCP propio")
        mcpCommand.font = .monospacedSystemFont(ofSize: 10, weight: .regular); mcpCommand.isSelectable = false
        if let mcp = values.mcp {
            mcpCommand.stringValue = mcp.command.replacingOccurrences(of: mcp.token, with: "••••••")
        } else { mcpCommand.stringValue = values.mcpProblem ?? "MCP: arrancando…" }
        mcpCommand.setAccessibilityLabel("Comando para conectar Claude Code; el token está oculto")
        add(mcpCommand, height: 44)
        copy.isEnabled = values.mcp != nil
        button(copy, label: "Copiar el comando de Claude Code") { [weak self] in
            guard let self, let mcp = self.values.mcp else { return }
            onCopy(mcp.command); show("Comando copiado (incluye el token).")
        }
        status.font = .systemFont(ofSize: 11); status.textColor = .secondaryLabelColor
        add(status, height: 32)
        frame.size = NSSize(width: calendar.frame.width + Self.columnWidth + 1, height: max(calendar.frame.height, contentHeight + 16))
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    func show(_ message: String) { status.stringValue = message; status.setAccessibilityLabel(message) }

    private var contentHeight: CGFloat { rows.reduce(16) { $0 + $1.1 + 6 } }
    private func add(_ view: NSView, height: CGFloat) { rows.append((view, height)); addSubview(view) }
    private func heading(_ text: String) {
        let label = NSTextField(labelWithString: text); label.font = .systemFont(ofSize: 12, weight: .semibold)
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
        let handler = SettingsHandler(action); handlers.append(handler)
        button.target = handler; button.action = #selector(SettingsHandler.clicked)
        button.bezelStyle = .rounded; button.controlSize = .small; button.setAccessibilityLabel(label)
        add(button, height: 22)
    }

    override func layout() {
        super.layout()
        calendar.frame.origin = .zero
        let x = calendar.frame.width + 17, width = Self.columnWidth - 32
        var y: CGFloat = 16
        for (index, (view, height)) in rows.enumerated() {
            // A «Guardar»/«Copiar» button sits at the right end of the field row above it.
            if let button = view as? NSButton, index > 0 {
                let field = rows[index - 1].0
                button.sizeToFit()
                button.frame.origin = NSPoint(x: x + width - button.frame.width, y: field.frame.minY)
                if field === mcpCommand { button.frame.origin.y = field.frame.maxY + 4; y = button.frame.maxY + 8 }
                else { field.frame.size.width = width - button.frame.width - 8 }
                continue
            }
            view.frame = NSRect(x: x, y: y, width: width, height: height)
            y += height + 6
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        NSRect(x: calendar.frame.width, y: 0, width: 1, height: bounds.height).fill()
    }
}

final class SettingsHandler: NSObject {
    let action: () -> Void
    init(_ action: @escaping () -> Void) { self.action = action }
    @objc func clicked() { action() }
}

extension DesktopOrganizer {
    /// The settings popover content: the calendar's own chooser plus the organizer's settings.
    func settingsView(calendar: NSView) -> OrganizerSettingsView {
        let view = OrganizerSettingsView(calendar: calendar, values: .init(notionWorkspaces: services.notionWorkspaces,
            closeDayTime: CloseDay.time(state.closeDay.minutes), distractions: (state.distractions ?? .standard).text,
            work: (state.work ?? .standard).text, mcp: mcp, mcpProblem: mcpProblem))
        let save = services.saveToken
        view.onSaveTodoist = { token in
            do { try save(.todoist, token); return "Token de Todoist guardado en el llavero. Se conecta al volver a abrir Deep Work." }
            catch { return "No se pudo guardar el token de Todoist en el llavero." }
        }
        view.onSaveNotion = { workspace, token in
            do { try save(.notion(workspace: workspace), token); return "Token de Notion (\(workspace)) guardado. Se conecta al volver a abrir Deep Work." }
            catch { return "No se pudo guardar el token de Notion en el llavero." }
        }
        view.onSaveCloseDay = { [weak self] text in
            guard let self, setCloseDayTime(text) else { return "Escribe la hora como 20:00." }
            return "Cerrar el día a las " + CloseDay.time(state.closeDay.minutes) + "."
        }
        view.onSaveDistractions = { [weak self] text in self?.setDistractions(text) ?? "" }
        view.onSaveWork = { [weak self] text in self?.setWork(text) ?? "" }
        view.onCopy = { [weak self] in self?.copyText($0) }
        return view
    }
}
