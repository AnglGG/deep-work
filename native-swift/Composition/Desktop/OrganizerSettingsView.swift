import AppKit
import ActivityDomain

/// Ajustes › General: on the left the connections (Todoist and Notion tokens, the MCP command), on the right the day
/// (close-day time, distractions). Calendars have their own tab. Tokens are written only when Ángel presses «Guardar»
/// next to the field he typed in.
final class OrganizerSettingsView: NSView {
    struct Values {
        var notionWorkspaces: [String]
        var closeDayTime: String
        /// «TikTok, Instagram, …» (Ajustes › Distracciones).
        var distractions: String = DistractionList.standard.text
        /// The full `claude mcp add …` command, and the token it carries (masked on screen).
        var mcp: (command: String, token: String)?
        var mcpProblem: String?
    }
    var onSaveTodoist: (String) -> String = { _ in "" }
    var onSaveNotion: (String, String) -> String = { _, _ in "" }
    var onSaveCloseDay: (String) -> String = { _ in "" }
    var onSaveDistractions: (String) -> String = { _ in "" }
    var onCopy: (String) -> Void = { _ in }

    let todoist = NSSecureTextField()
    let todoistSave = NSButton(title: "Guardar", target: nil, action: nil)
    var notion: [(workspace: String, field: NSSecureTextField, save: NSButton)] = []
    let closeDay = NSTextField()
    let closeDaySave = NSButton(title: "Guardar", target: nil, action: nil)
    let distractions = NSTextField()
    let distractionsSave = NSButton(title: "Guardar", target: nil, action: nil)
    let mcpCommand = NSTextField(wrappingLabelWithString: "")
    let copy = NSButton(title: "Copiar", target: nil, action: nil)
    let status = NSTextField(wrappingLabelWithString: "")
    private var labels: [NSTextField] = []
    private var handlers: [SettingsHandler] = []
    /// Each column's rows, top-down: 0 «Conexiones», 1 «Tu día».
    private var columns: [[(NSView, CGFloat)]] = [[], []]
    private var current = 0
    private let values: Values
    static let columnWidth: CGFloat = 400

    init(values: Values) {
        self.values = values
        super.init(frame: .zero)
        title("Conexiones")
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
        current = 1
        title("Tu día")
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
        note("Lo demás cuenta como trabajo. Solo apps (no las webs del Mac); el iPhone llega con retraso.")
        status.font = .systemFont(ofSize: 11); status.textColor = .secondaryLabelColor
        addSubview(status)
        frame.size = NSSize(width: 2 * Self.columnWidth + Self.gutter, height: contentHeight + 44)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    func show(_ message: String) { status.stringValue = message; status.setAccessibilityLabel(message) }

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
        let handler = SettingsHandler(action); handlers.append(handler)
        button.target = handler; button.action = #selector(SettingsHandler.clicked)
        button.bezelStyle = .rounded; button.controlSize = .small; button.setAccessibilityLabel(label)
        add(button, height: 22)
    }

    override func layout() {
        super.layout()
        let height = place(apply: true)
        // What the last «Guardar» or «Copiar» did, under both columns.
        status.frame = NSRect(x: 24, y: height + 8, width: bounds.width - 48, height: 32)
    }
    /// Lays the two columns out top-down (or only measures them) and returns the taller one's height.
    @discardableResult private func place(apply: Bool) -> CGFloat {
        var bottom: CGFloat = 0
        for (column, rows) in columns.enumerated() {
            let x = CGFloat(column) * (Self.columnWidth + Self.gutter) + 24, width = Self.columnWidth - 48
            var y: CGFloat = 20, frames: [NSRect] = []
            for (index, (view, height)) in rows.enumerated() {
                // A «Guardar»/«Copiar» button sits at the right end of the field row above it (under the MCP command).
                if let button = view as? NSButton, index > 0 {
                    let field = rows[index - 1].0, above = frames[index - 1]
                    button.sizeToFit()
                    var frame = NSRect(origin: NSPoint(x: x + width - button.frame.width, y: above.minY), size: button.frame.size)
                    if field === mcpCommand { frame.origin.y = above.maxY + 4; y = frame.maxY + 8 }
                    else if apply { field.frame.size.width = width - button.frame.width - 8 }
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

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        NSRect(x: Self.columnWidth, y: 20, width: Self.gutter, height: max(0, contentHeight - 20)).fill()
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

    /// Ajustes › General: connections, the day and the MCP command.
    func settingsView() -> OrganizerSettingsView {
        let view = OrganizerSettingsView(values: .init(notionWorkspaces: services.notionWorkspaces,
            closeDayTime: CloseDay.time(state.closeDay.minutes), distractions: (state.distractions ?? .standard).text, mcp: mcp, mcpProblem: mcpProblem))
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
        view.onCopy = { [weak self] in self?.copyText($0) }
        return view
    }
}
