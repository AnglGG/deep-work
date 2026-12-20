import AppKit
import TasksDomain
import TasksUI
import MotionSystem

/// Ajustes · Proyectos (AjustesProyectos): the projects on the left with their lists and open-task counts, the chosen
/// one on the right with its name, logo, the lists that go to it, the lists without a project and «Restablecer
/// automático». Every change goes out through `onChange` with the new settings; the composition saves them.
final class ProjectSettingsView: NSView, NSTextFieldDelegate, PointerCursor {
    private(set) var catalog: ProjectCatalog
    private(set) var items: [TaskItem]
    private(set) var selected: String?
    var onChange: (ProjectSettings) -> Void = { _ in }
    /// Shows the image chooser and answers with a file path (production: an open panel; checks: a fixed answer).
    var chooseImage: (@escaping (String?) -> Void) -> Void = { $0(nil) }

    let name = NSTextField()
    let addProject = SettingsLinkButton(title: "+", label: "Nuevo proyecto", size: 16)
    let removeProject = SettingsLinkButton(title: "−", label: "Quitar proyecto", size: 16)
    let changeLogo = SettingsLinkButton(title: "Cambiar logo…", label: "Cambiar el logo del proyecto", underline: true)
    let addList = SettingsLinkButton(title: "Añadir una lista…", label: "Añadir una lista a este proyecto", underline: true, color: Theme.text)
    let reset = SettingsLinkButton(title: "Restablecer automático", label: "Restablecer automático", bordered: true)
    private(set) var rowButtons: [(String, NSRect)] = []
    private(set) var removeButtons: [SettingsLinkButton] = []
    private(set) var chooseButtons: [SettingsLinkButton] = []
    private var handlers: [SettingsHandler] = []

    static let size = NSSize(width: 900, height: 600), listWidth: CGFloat = 380

    init(catalog: ProjectCatalog, items: [TaskItem], selected: String? = nil) {
        self.catalog = catalog; self.items = items
        self.selected = selected ?? catalog.settings.list.first?.name
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        name.font = .systemFont(ofSize: 15, weight: .semibold); name.isBordered = false; name.drawsBackground = false; name.focusRingType = .none
        name.delegate = self; name.setAccessibilityLabel("Nombre del proyecto")
        addSubview(name)
        for button in [addProject, removeProject, changeLogo, addList, reset] { addSubview(button) }
        addProject.handler = { [weak self] in self?.newProject() }
        removeProject.handler = { [weak self] in self?.removeSelected() }
        changeLogo.handler = { [weak self] in self?.logoMenu() }
        addList.handler = { [weak self] in self?.addListMenu() }
        reset.handler = { [weak self] in self?.resetSelected() }
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Proyectos")
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    // MARK: Model

    var project: ProjectSettings.Project? { catalog.settings.list.first { $0.name == selected } }
    var lists: [(key: String, project: String?, how: ProjectCatalog.How?, count: Int)] { catalog.lists(items) }
    var mine: [(key: String, project: String?, how: ProjectCatalog.How?, count: Int)] { lists.filter { $0.project == selected && selected != nil } }
    var loose: [(key: String, project: String?, how: ProjectCatalog.How?, count: Int)] { lists.filter { $0.project == nil && $0.count > 0 } }
    func count(_ project: String) -> Int {
        items.filter { $0.parentID == nil && !$0.completed && catalog.project($0) == project }.count
    }
    func sources(_ project: String) -> String {
        lists.filter { $0.project == project }.map { catalog.listName($0.key).replacingOccurrences(of: " · ", with: " ") }.joined(separator: " · ")
    }

    func update(catalog: ProjectCatalog, items: [TaskItem]) {
        self.catalog = catalog; self.items = items
        if project == nil { selected = catalog.settings.list.first?.name }
        refresh()
    }
    func select(_ name: String) { selected = name; refresh() }

    private func change(_ edit: (inout ProjectSettings) -> Void) {
        var settings = catalog.settings
        edit(&settings)
        guard settings != catalog.settings else { return }
        catalog.settings = settings
        onChange(settings)
        refresh()
    }
    func rename(_ old: String, to new: String) {
        let new = new.trimmingCharacters(in: .whitespaces)
        guard !new.isEmpty, new != old, !catalog.settings.list.contains(where: { $0.name == new }) else { name.stringValue = old; return }
        change { settings in
            if let index = settings.list.firstIndex(where: { $0.name == old }) { settings.list[index].name = new }
            for index in settings.list.indices { settings.list[index].combines = settings.list[index].combines?.map { $0 == old ? new : $0 } }
            settings.lists = settings.lists.mapValues { $0 == old ? new : $0 }
        }
        selected = new; refresh()
    }
    func assign(_ key: String, to project: String?) { change { $0.lists[key] = project ?? "" } }
    func setLogo(path: String?, icon: String?) {
        guard let selected else { return }
        change { settings in
            if let index = settings.list.firstIndex(where: { $0.name == selected }) { settings.list[index].logo = path; settings.list[index].icon = icon }
        }
    }
    func newProject() {
        var name = "Proyecto nuevo", n = 2
        while catalog.settings.list.contains(where: { $0.name == name }) { name = "Proyecto nuevo \(n)"; n += 1 }
        change { $0.list.append(.init(name: name)) }
        select(name)
        window?.makeFirstResponder(self.name)
    }
    func removeSelected() {
        guard let selected else { return }
        change { settings in
            settings.list.removeAll { $0.name == selected }
            settings.lists = settings.lists.filter { $0.value != selected }
        }
        self.selected = catalog.settings.list.first?.name; refresh()
    }
    /// Undoes Ángel's choices about this project: lists chosen for it, and lists he took away from it.
    func resetSelected() {
        guard let selected else { return }
        let automatic = ProjectCatalog(settings: ProjectSettings(list: catalog.settings.list), notionNames: catalog.notionNames)
        change { settings in
            settings.lists = settings.lists.filter { key, value in value != selected && automatic.automatic(key)?.project != selected }
        }
    }

    // MARK: Menus

    private func menu(_ entries: [(String, () -> Void)]) -> NSMenu {
        let menu = NSMenu()
        for (title, action) in entries {
            if title == "-" { menu.addItem(.separator()); continue }
            let handler = SettingsHandler(action); handlers.append(handler)
            let item = NSMenuItem(title: title, action: #selector(SettingsHandler.clicked), keyEquivalent: "")
            item.target = handler; menu.addItem(item)
        }
        return menu
    }
    private func pop(_ menu: NSMenu, under view: NSView) {
        guard window?.isVisible == true else { return }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.bounds.height + 4), in: view)
    }
    /// «Cambiar logo…»: an image file, one of the violet icons, or the initial.
    func logoEntries() -> [(String, () -> Void)] {
        [("Imagen…", { [weak self] in self?.chooseImage { path in if let path { self?.setLogo(path: path, icon: nil) } } }), ("-", {}),
         ("Icono: huella", { [weak self] in self?.setLogo(path: nil, icon: "fingerprint") }),
         ("Icono: calendario", { [weak self] in self?.setLogo(path: nil, icon: "calendar-days") }),
         ("Icono: servidor", { [weak self] in self?.setLogo(path: nil, icon: "server") }), ("-", {}),
         ("Solo la inicial", { [weak self] in self?.setLogo(path: nil, icon: nil) })]
    }
    func logoMenu() { pop(menu(logoEntries()), under: changeLogo) }
    /// «Añadir una lista…»: every list that does not go to this project yet.
    func addListEntries() -> [(String, () -> Void)] {
        guard let selected else { return [] }
        return lists.filter { $0.project != selected }.map { list in
            (catalog.listName(list.key), { [weak self] in self?.assign(list.key, to: selected) })
        }
    }
    func addListMenu() { pop(menu(addListEntries()), under: addList) }
    func chooseEntries(_ key: String) -> [(String, () -> Void)] {
        catalog.settings.list.map { project in (project.name, { [weak self] in self?.assign(key, to: project.name) }) }
    }

    // MARK: Layout and drawing

    /// Left rows: padding 4 8, each 7 10 with a 20 px logo, the name and its lists, the count on the right.
    static let rowHeight: CGFloat = 46, introHeight: CGFloat = 14 + 40 + 4
    var detailX: CGFloat { Self.listWidth + 1 + 26 }
    var detailWidth: CGFloat { bounds.width - detailX - 26 }
    private var listsTop: CGFloat = 0, looseTop: CGFloat = 0, noteTop: CGFloat = 0

    func refresh() {
        let project = self.project
        name.isHidden = project == nil; changeLogo.isHidden = project == nil; addList.isHidden = project == nil
        reset.isHidden = project == nil; removeProject.isEnabled = project != nil
        if let project, name.currentEditor() == nil { name.stringValue = project.name }
        rowButtons = catalog.settings.list.enumerated().map { index, project in
            (project.name, NSRect(x: 8, y: Self.introHeight + 4 + CGFloat(index) * (Self.rowHeight + 1), width: Self.listWidth - 16, height: Self.rowHeight))
        }
        removeButtons.forEach { $0.removeFromSuperview() }; chooseButtons.forEach { $0.removeFromSuperview() }
        removeButtons = mine.map { list in
            let button = SettingsLinkButton(title: "✕", label: "Quitar «\(catalog.listName(list.key))» de este proyecto", size: 12)
            button.handler = { [weak self] in self?.assign(list.key, to: nil) }
            addSubview(button); return button
        }
        chooseButtons = loose.map { list in
            let button = SettingsLinkButton(title: "Elegir proyecto ▾", label: "Elegir proyecto para «\(catalog.listName(list.key))»", bordered: true)
            button.handler = { [weak self, weak button] in
                guard let self, let button else { return }
                pop(menu(chooseEntries(list.key)), under: button)
            }
            addSubview(button); return button
        }
        needsLayout = true; needsDisplay = true
    }

    override func layout() {
        super.layout()
        let x = detailX
        name.frame = NSRect(x: x + 48 + 14 + 8, y: 22 + 4, width: 220 - 16, height: 24)
        changeLogo.sizeToFit(); changeLogo.frame.origin = NSPoint(x: x + 48 + 14, y: name.frame.maxY + 6)
        listsTop = 22 + 48 + 18
        let listRows = CGFloat(mine.count)
        let box = NSRect(x: x, y: listsTop + 15 + 8, width: detailWidth, height: max(1, listRows) * 38)
        for (index, button) in removeButtons.enumerated() {
            button.frame = NSRect(x: box.maxX - 12 - 14, y: box.minY + CGFloat(index) * 38 + 12, width: 14, height: 14)
        }
        addList.sizeToFit(); addList.frame.origin = NSPoint(x: x, y: box.maxY + 8)
        looseTop = addList.frame.maxY + 18
        for (index, button) in chooseButtons.enumerated() {
            button.sizeToFit()
            button.frame = NSRect(x: x + detailWidth - 12 - button.frame.width, y: looseTop + 15 + 8 + CGFloat(index) * 46 + 9, width: button.frame.width, height: 24)
        }
        noteTop = looseTop + (loose.isEmpty ? 0 : 15 + 8 + CGFloat(loose.count) * 46 + 18)
        let resetTop = noteTop + noteHeight + 18
        reset.sizeToFit(); reset.frame = NSRect(x: x, y: resetTop, width: reset.frame.width + 20, height: 30)
        addProject.frame = NSRect(x: 12, y: bounds.height - 8 - 28, width: 28, height: 28)
        removeProject.frame = NSRect(x: 42, y: bounds.height - 8 - 28, width: 28, height: 28)
        needsDisplay = true
    }

    static let note = "Notion «Budgy tasks» → Budgy. Cada proyecto de Todoist → el proyecto con el mismo nombre (sin distinguir mayúsculas ni tildes). Una lista nueva sin coincidencia queda en «Sin proyecto» hasta que la asignes. Lo que cambies aquí manda sobre lo automático."
    var noteText: NSAttributedString {
        let paragraph = NSMutableParagraphStyle(); paragraph.lineHeightMultiple = 1.2
        let text = NSMutableAttributedString(string: "Automático. ", attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: Theme.text, .paragraphStyle: paragraph])
        text.append(NSAttributedString(string: Self.note, attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: Theme.text2, .paragraphStyle: paragraph]))
        return text
    }
    var noteHeight: CGFloat { ceil(noteText.boundingRect(with: NSSize(width: detailWidth - 24, height: 1000), options: .usesLineFragmentOrigin).height) + 20 }

    private func text(_ string: String, x: CGFloat, y: CGFloat, width: CGFloat, size: CGFloat, weight: NSFont.Weight = .regular,
                      color: NSColor = Theme.text, alignment: NSTextAlignment = .left, kern: CGFloat = 0) {
        let paragraph = NSMutableParagraphStyle(); paragraph.alignment = alignment; paragraph.lineBreakMode = .byTruncatingTail
        (string as NSString).draw(with: NSRect(x: x, y: y, width: width, height: size + 6), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: paragraph, .kern: kern])
    }
    private func caption(_ string: String, y: CGFloat) {
        text(string.uppercased(), x: detailX, y: y, width: detailWidth, size: 11, weight: .semibold, color: Theme.text2, kern: 0.66)
    }
    private func dot(_ key: String, at point: NSPoint) {
        (key.hasPrefix("todoist") ? Theme.rgb(0xDB4C3F) : Theme.color(0x37352F, 0xCFCFCB)).setFill()
        NSBezierPath(ovalIn: NSRect(x: point.x, y: point.y, width: 8, height: 8)).fill()
    }

    override func draw(_ dirtyRect: NSRect) {
        Theme.surface.setFill(); bounds.fill()
        Theme.line.setFill(); NSRect(x: Self.listWidth, y: 0, width: 1, height: bounds.height).fill()
        Theme.hair.setFill(); NSRect(x: 0, y: bounds.height - 44, width: Self.listWidth, height: 1).fill()
        let paragraph = NSMutableParagraphStyle(); paragraph.lineHeightMultiple = 1.2
        NSAttributedString(string: "Cada tarea toma el proyecto de su lista de origen. Se asigna solo y puedes cambiarlo.",
            attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: Theme.text2, .paragraphStyle: paragraph])
            .draw(with: NSRect(x: 16, y: 14, width: Self.listWidth - 32, height: 40), options: .usesLineFragmentOrigin)
        for (project, rect) in rowButtons {
            let on = project == selected
            if on { Theme.accent.setFill(); NSBezierPath(continuousRect: rect, radius: 7).fill() }
            let settings = catalog.settings.list.first { $0.name == project }
            TaskProject(name: project, logo: settings.flatMap { ProjectLogos.image($0, in: catalog.settings.list) }).draw(in: NSRect(x: rect.minX + 10, y: rect.midY - 10, width: 20, height: 20), radius: 5)
            let secondary = on ? NSColor.white.withAlphaComponent(0.8) : Theme.text2
            let countText = "\(count(project))", countWidth: CGFloat = 30
            let lists = sources(project)
            text(project, x: rect.minX + 40, y: lists.isEmpty ? rect.midY - 9 : rect.minY + 6, width: rect.width - 40 - countWidth - 10, size: 13, weight: .medium, color: on ? NSColor.white : Theme.text)
            text(lists, x: rect.minX + 40, y: rect.minY + 24, width: rect.width - 40 - countWidth - 10, size: 11, color: secondary)
            text(countText, x: rect.maxX - 10 - countWidth, y: rect.midY - 8, width: countWidth, size: 12, color: secondary, alignment: .right)
        }
        guard let project else { return }
        let x = detailX
        // The name field (`.dw-input`): control fill, line-strong border, radius 6.
        let field = NSBezierPath(continuousRect: name.frame.insetBy(dx: -8.5, dy: -0.5), radius: 6)
        Theme.control.setFill(); field.fill(); Theme.lineStrong.setStroke(); field.lineWidth = 1; field.stroke()
        let logo = NSRect(x: x, y: 22, width: 48, height: 48)
        TaskProject(name: project.name, logo: ProjectLogos.image(project, in: catalog.settings.list)).draw(in: logo, radius: 11)
        Theme.line.setStroke(); let ring = NSBezierPath(continuousRect: logo.insetBy(dx: -0.5, dy: -0.5), radius: 11.5); ring.lineWidth = 1; ring.stroke()
        text("· imagen o icono", x: changeLogo.frame.maxX + 4, y: changeLogo.frame.minY, width: 200, size: 12, color: Theme.text2)
        caption("Listas que van a \(project.name)", y: listsTop)
        let box = NSRect(x: x, y: listsTop + 15 + 8, width: detailWidth, height: max(1, CGFloat(mine.count)) * 38)
        let border = NSBezierPath(continuousRect: box.insetBy(dx: 0.5, dy: 0.5), radius: 7.5)
        Theme.line.setStroke(); border.lineWidth = 1; border.stroke()
        if mine.isEmpty { text("Ninguna lista todavía", x: box.minX + 12, y: box.minY + 10, width: box.width - 24, size: 13, color: Theme.text2) }
        for (index, list) in mine.enumerated() {
            let top = box.minY + CGFloat(index) * 38
            if index > 0 { Theme.hair.setFill(); NSRect(x: box.minX + 1, y: top, width: box.width - 2, height: 1).fill() }
            dot(list.key, at: NSPoint(x: box.minX + 12, y: top + 15))
            text(catalog.listName(list.key), x: box.minX + 30, y: top + 10, width: box.width - 180, size: 13)
            let how = list.how == .automatic ? "automático" : list.how == .sameName ? "mismo nombre" : "elegida"
            text(how, x: box.maxX - 12 - 14 - 10 - 120, y: top + 12, width: 120, size: 11, color: Theme.text2, alignment: .right)
        }
        if !loose.isEmpty {
            caption("Sin proyecto · \(loose.count)", y: looseTop)
            for (index, list) in loose.enumerated() {
                let row = NSRect(x: x, y: looseTop + 15 + 8 + CGFloat(index) * 46, width: detailWidth, height: 42)
                let dashed = NSBezierPath(continuousRect: row.insetBy(dx: 0.5, dy: 0.5), radius: 7.5)
                dashed.setLineDash([4, 3], count: 2, phase: 0); Theme.lineStrong.setStroke(); dashed.lineWidth = 1; dashed.stroke()
                dot(list.key, at: NSPoint(x: row.minX + 12, y: row.midY - 4))
                let name = catalog.listName(list.key), tasks = list.count == 1 ? " · 1 tarea" : " · \(list.count) tareas"
                let nameWidth = ceil((name as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13)]).width)
                text(name, x: row.minX + 30, y: row.midY - 9, width: min(nameWidth, row.width - 200), size: 13)
                text(tasks, x: row.minX + 30 + min(nameWidth, row.width - 200), y: row.midY - 8, width: 90, size: 12, color: Theme.text2)
            }
        }
        let note = NSRect(x: x, y: noteTop, width: detailWidth, height: noteHeight)
        Theme.sunken.setFill(); NSBezierPath(continuousRect: note, radius: 8).fill()
        noteText.draw(with: note.insetBy(dx: 12, dy: 10), options: .usesLineFragmentOrigin)
        text("Deshace tus cambios en este proyecto.", x: reset.frame.maxX + 8, y: reset.frame.midY - 8, width: 260, size: 12, color: Theme.text2)
    }

    /// The project rows on the left are clicked to open their settings.
    func pointerCursor(at point: NSPoint) -> NSCursor? { rowButtons.contains { $0.1.contains(point) } ? .pointingHand : nil }
    override func updateTrackingAreas() {
        super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with event: NSEvent) { Pointer.update(event) }
    override func mouseExited(with event: NSEvent) { Pointer.update(event) }
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let (project, _) = rowButtons.first(where: { $0.1.contains(point) }) { window?.makeFirstResponder(nil); select(project) }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard let project else { return }
        rename(project.name, to: name.stringValue)
    }

    override func accessibilityChildren() -> [Any]? {
        let rows = rowButtons.map { project, rect -> NSAccessibilityElement in
            let element = NSAccessibilityElement()
            element.setAccessibilityRole(.button); element.setAccessibilityParent(self); element.setAccessibilityFrameInParentSpace(rect)
            element.setAccessibilityLabel("\(project), \(count(project)) tareas"); element.setAccessibilityValue(project == selected ? 1 : 0)
            return element
        }
        return rows as [Any] + subviews.filter { !$0.isHidden }
    }
}

/// A settings control drawn with the theme: a text link, a small icon or a bordered button (`.dw-btn`).
final class SettingsLinkButton: NSButton {
    var handler: () -> Void = {}
    let underline: Bool, boxed: Bool, size: CGFloat, color: NSColor
    /// A tab of the Ajustes bar: the chosen one sits on `segOn`.
    var tab = false
    var on = false { didSet { needsDisplay = true } }
    private(set) var feedback: ControlFeedback!
    init(title: String, label: String, size: CGFloat = 12, underline: Bool = false, bordered: Bool = false, color: NSColor = Theme.text2) {
        self.underline = underline; self.boxed = bordered; self.size = size; self.color = bordered ? Theme.text : color
        super.init(frame: .zero)
        feedback = ControlFeedback(self, scales: bordered)
        self.title = title; isBordered = false; target = self; action = #selector(invoke)
        setAccessibilityLabel(label)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc func invoke() { handler() }
    override func mouseDown(with event: NSEvent) { feedback.press(true); super.mouseDown(with: event); feedback.press(false) }
    override var isFlipped: Bool { true }
    var attributes: [NSAttributedString.Key: Any] {
        var value: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: tab && on ? .semibold : .regular),
            .foregroundColor: !isEnabled ? Theme.muted : tab ? (on ? Theme.text : feedback.blend(Theme.text2, Theme.text)) : boxed ? color : feedback.blend(color, Theme.text)]
        if underline { value[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        return value
    }
    override func sizeToFit() {
        let text = (title as NSString).size(withAttributes: attributes)
        frame.size = NSSize(width: ceil(text.width) + (boxed ? 20 : 0), height: boxed ? 24 : ceil(text.height))
    }
    override func draw(_ dirtyRect: NSRect) {
        if tab {
            let shape = NSBezierPath(continuousRect: bounds, radius: 6)
            if on { Theme.segOn.setFill(); shape.fill() } else { feedback.fill(shape) }
        } else if boxed {
            let shape = NSBezierPath(continuousRect: bounds.insetBy(dx: 0.5, dy: 0.5), radius: 6.5)
            Theme.control.setFill(); shape.fill(); feedback.fill(shape); Theme.line.setStroke(); shape.lineWidth = 1; shape.stroke()
        } else if !underline { feedback.fill(NSBezierPath(continuousRect: bounds, radius: 6)) }
        let text = title as NSString, measured = text.size(withAttributes: attributes)
        text.draw(at: NSPoint(x: (bounds.width - measured.width) / 2, y: (bounds.height - measured.height) / 2), withAttributes: attributes)
    }
}

/// The Ajustes popover: «Calendarios» (what shows and where sessions are written), «General» (connections and the
/// day) and «Proyectos». The popover takes its size when it opens, so the panel is as large as the larger tab.
final class OrganizerSettingsPanel: NSView {
    let calendars: NSView
    let general: OrganizerSettingsView
    /// General scrolls when its content (Notion's result unfolded) is taller than the room the popover gives it.
    let generalScroll = NSScrollView()
    let projects: ProjectSettingsView
    let calendarsTab = SettingsLinkButton(title: "Calendarios", label: "Calendarios", size: 13)
    let generalTab = SettingsLinkButton(title: "General", label: "General", size: 13)
    let projectsTab = SettingsLinkButton(title: "Proyectos", label: "Proyectos", size: 13)
    static let barHeight: CGFloat = 44
    private(set) var tab: OrganizerSettingsTab
    private var tabs: [(OrganizerSettingsTab, SettingsLinkButton, NSView)] {
        [(.calendars, calendarsTab, calendars), (.general, generalTab, generalScroll), (.projects, projectsTab, projects)]
    }

    init(calendars: NSView, general: OrganizerSettingsView, projects: ProjectSettingsView, tab: OrganizerSettingsTab) {
        self.calendars = calendars; self.general = general; self.projects = projects; self.tab = tab
        super.init(frame: NSRect(x: 0, y: 0, width: max(general.frame.width, projects.frame.width),
                                 height: Self.barHeight + max(general.frame.height, projects.frame.height)))
        generalScroll.drawsBackground = false; generalScroll.hasVerticalScroller = true; generalScroll.autohidesScrollers = true
        generalScroll.borderType = .noBorder; generalScroll.documentView = general
        for view in [calendars, generalScroll, projects, calendarsTab, generalTab, projectsTab] as [NSView] { addSubview(view) }
        for (kind, button, _) in tabs {
            button.tab = true; button.setAccessibilityRole(.radioButton)
            button.handler = { [weak self] in self?.show(kind) }
        }
        show(tab)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    func show(_ tab: OrganizerSettingsTab) {
        self.tab = tab
        for (kind, button, view) in tabs {
            view.isHidden = kind != tab; button.on = kind == tab; button.setAccessibilityValue(kind == tab ? 1 : 0)
        }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let buttons = tabs.map(\.1)
        buttons.forEach { $0.sizeToFit() }
        let width = buttons.reduce(0) { $0 + $1.frame.width + 14 } + 4 * CGFloat(buttons.count - 1)
        var x = (bounds.width - width) / 2
        for button in buttons {
            button.frame = NSRect(x: x, y: 10, width: button.frame.width + 14, height: 26); x = button.frame.maxX + 4
        }
        let body = NSRect(x: 0, y: Self.barHeight, width: bounds.width, height: bounds.height - Self.barHeight)
        calendars.frame = body; projects.frame = body
        generalScroll.frame = NSRect(x: (bounds.width - general.frame.width) / 2, y: Self.barHeight, width: general.frame.width, height: body.height)
        // The document keeps its own height (it grows with Notion's result); never shorter than the room.
        general.frame = NSRect(x: 0, y: 0, width: general.frame.width, height: max(general.frame.height, body.height))
    }

    override func draw(_ dirtyRect: NSRect) {
        // Its own warm ground (never the popover's white), as the calendar card.
        Theme.surface.setFill(); bounds.fill()
        Theme.hair.setFill(); NSRect(x: 0, y: Self.barHeight - 1, width: bounds.width, height: 1).fill()
    }
}

extension DesktopOrganizer {
    /// The settings popover content: it opens on «Calendarios», on «Proyectos» from «Editar proyectos…» and on
    /// «General» from the empty column's «Abrir Ajustes».
    func settingsPanel(calendar: NSView) -> OrganizerSettingsPanel {
        let panel = OrganizerSettingsPanel(calendars: calendar, general: settingsView(), projects: projectSettingsView(), tab: settingsTab)
        settingsTab = .calendars
        return panel
    }
}
