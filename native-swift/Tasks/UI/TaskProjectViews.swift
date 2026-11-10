import AppKit

/// The column's project filter (TareasV2): the layers icon or a stack of the chosen logos, the label, a chevron,
/// «N tareas» and, while filtered, a ✕ that shows every project again. 32 px high, sunken while its menu is open.
final class TaskFilterButton: NSButton {
    var style: TaskStyle
    var projects = TaskProjects() { didSet { needsDisplay = true; syncLabel() } }
    var count = 0 { didSet { needsDisplay = true; syncLabel() } }
    var open = false { didSet { needsDisplay = true } }
    var onOpen: () -> Void = {}
    var onClear: () -> Void = {}
    override var acceptsFirstResponder: Bool { true }
    private(set) var feedback: ControlFeedback!

    init(style: TaskStyle) {
        self.style = style
        super.init(frame: .zero)
        feedback = ControlFeedback(self)
        isBordered = false; focusRingType = .none; title = ""; target = self; action = #selector(invoke)
        setAccessibilityRole(.popUpButton)
        syncLabel()
    }
    required init?(coder: NSCoder) { fatalError() }

    var countText: String { count == 1 ? "1 tarea" : "\(count) tareas" }
    /// The ✕ (18 × 18) at the right end, only while filtered.
    var clearRect: NSRect? {
        projects.filter.isEmpty ? nil : NSRect(x: bounds.width - 8 - 18, y: (bounds.height - 18) / 2, width: 18, height: 18)
    }
    @objc func invoke() {
        if let clear = clearRect, let event = NSApp.currentEvent, event.type == .leftMouseUp,
           clear.insetBy(dx: -3, dy: -3).contains(convert(event.locationInWindow, from: nil)) { onClear(); return }
        onOpen()
    }
    private func syncLabel() {
        setAccessibilityLabel("Filtrar por proyecto: " + projects.label + ", " + countText)
        setAccessibilityValue(projects.label)
    }
    override var isFlipped: Bool { true }
    override func mouseDown(with event: NSEvent) { feedback.press(true); super.mouseDown(with: event); feedback.press(false) }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8)
        if open { style.tray.setFill(); shape.fill() } else { feedback.fill(shape) }
        var x: CGFloat = 8
        let chosen = projects.list.filter { projects.filter.contains($0.name) }
        if chosen.isEmpty {
            TaskIcons.layers(in: NSRect(x: x, y: (bounds.height - 16) / 2, width: 16, height: 16), color: style.muted)
            x += 16 + 8
        } else {
            // Logos overlap by 4 px (margin-right −4), the first on top.
            for (index, project) in chosen.prefix(3).enumerated().reversed() {
                project.draw(in: NSRect(x: x + CGFloat(index) * 12, y: (bounds.height - 16) / 2, width: 16, height: 16), radius: 4)
            }
            x += CGFloat(min(3, chosen.count)) * 12 + 4 + 8
        }
        let right = bounds.width - 8 - (clearRect == nil ? 0 : 18 + 8)
        let countWidth = style.width(countText, style.digits(12))
        let font = style.font(13, .semibold)
        let labelWidth = min(style.width(projects.label, font), right - countWidth - 16 - x - 18)
        style.line(projects.label, x: x, top: 0, width: labelWidth, height: bounds.height, font: font, color: style.foreground)
        TaskIcons.chevron(in: NSRect(x: x + labelWidth + 8, y: (bounds.height - 10) / 2, width: 10, height: 10), color: style.foreground)
        style.line(countText, x: right - countWidth, top: 0, width: countWidth, height: bounds.height, font: style.digits(12), color: style.muted, alignment: .right)
        if let clear = clearRect {
            style.track.setFill(); NSBezierPath(ovalIn: clear).fill()
            style.line("✕", x: clear.minX, top: clear.minY, width: clear.width, height: clear.height, font: style.font(11), color: style.muted, alignment: .center)
        }
        if window?.firstResponder === self {
            style.active.setStroke()
            let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 7, yRadius: 7); ring.lineWidth = 1.5; ring.stroke()
        }
    }
}

/// The filter's menu (296 px, pop shadow): «Todos los proyectos», the projects with their task counts and a ✓ on
/// the chosen ones, «Agrupar por proyecto», «Editar proyectos en Ajustes…» and the hint. A click keeps only that
/// project and closes; ⌘-click adds or removes it and keeps the menu open.
final class TaskProjectMenu: NSView, PointerCursor {
    enum Row: Equatable { case all, project(String), group, settings }
    let style: TaskStyle
    var projects: TaskProjects { didSet { needsDisplay = true } }
    /// Tasks of the visible tab per project (every project, whatever the filter), and their total.
    var counts: [String: Int] { didSet { needsDisplay = true } }
    var total: Int { didSet { needsDisplay = true } }
    var hovered: Row? { didSet { if hovered != oldValue { needsDisplay = true } } }
    var onChoose: (Row, Bool) -> Void = { _, _ in }

    static let width: CGFloat = 296, rowHeight: CGFloat = 30, padding: CGFloat = 6, separator: CGFloat = 9, footer: CGFloat = 2 + 6 + 13 + 4

    init(style: TaskStyle, projects: TaskProjects, counts: [String: Int], total: Int) {
        self.style = style; self.projects = projects; self.counts = counts; self.total = total
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: Self.height(projects.list.count)))
        wantsLayer = true
        shadow = {
            let shadow = NSShadow(); shadow.shadowBlurRadius = 16; shadow.shadowOffset = NSSize(width: 0, height: -12)
            shadow.shadowColor = Theme.popShadow; return shadow
        }()
        setAccessibilityElement(true); setAccessibilityRole(.menu); setAccessibilityLabel("Filtrar por proyecto")
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    static func height(_ projects: Int) -> CGFloat {
        padding + rowHeight + separator + CGFloat(projects) * (rowHeight + 1) + separator + rowHeight + 1 + rowHeight + footer + padding
    }

    /// Rows with their frames, top to bottom.
    var rows: [(Row, NSRect)] {
        let x = Self.padding, width = bounds.width - 2 * Self.padding
        var y = Self.padding, result: [(Row, NSRect)] = []
        result.append((.all, NSRect(x: x, y: y, width: width, height: Self.rowHeight))); y += Self.rowHeight + Self.separator
        for project in projects.list {
            result.append((.project(project.name), NSRect(x: x, y: y, width: width, height: Self.rowHeight))); y += Self.rowHeight + 1
        }
        y += Self.separator - 1
        result.append((.group, NSRect(x: x, y: y, width: width, height: Self.rowHeight))); y += Self.rowHeight + 1
        result.append((.settings, NSRect(x: x, y: y, width: width, height: Self.rowHeight)))
        return result
    }
    func row(at point: NSPoint) -> Row? { rows.first { $0.1.contains(point) }?.0 }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        hovered = row(at: point); (pointerCursor(at: point) ?? .arrow).set()
    }
    override func mouseExited(with event: NSEvent) { hovered = nil; Pointer.update(event) }
    func pointerCursor(at point: NSPoint) -> NSCursor? { row(at: point) == nil ? nil : .pointingHand }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        guard let row = row(at: convert(event.locationInWindow, from: nil)) else { return }
        onChoose(row, event.modifierFlags.contains(.command))
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10)
        Theme.popBackground.setFill(); shape.fill()
        let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 9.5, yRadius: 9.5)
        Theme.popRing.setStroke(); ring.lineWidth = 1; ring.stroke()
        let font = style.font(13)
        for (row, rect) in rows {
            if row == hovered { style.tray.setFill(); NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).fill() }
            let icon = NSRect(x: rect.minX + 8, y: rect.minY + 7, width: 16, height: 16)
            let textX = icon.maxX + 9, checkX = rect.maxX - 8 - 16
            func count(_ n: Int) {
                let text = "\(n)", width = style.width(text, style.digits(12))
                style.line(text, x: checkX - 9 - width, top: rect.minY, width: width, height: rect.height, font: style.digits(12), color: style.muted, alignment: .right)
            }
            switch row {
            case .all:
                TaskIcons.layers(in: icon, color: style.muted)
                style.line("Todos los proyectos", x: textX, top: rect.minY, width: checkX - textX - 40, height: rect.height, font: font, color: style.foreground)
                count(total)
            case let .project(name):
                let project = projects.list.first { $0.name == name } ?? TaskProject(name: name)
                project.draw(in: icon, radius: 4)
                let n = counts[name] ?? 0
                style.line(name, x: textX, top: rect.minY, width: checkX - textX - 40, height: rect.height, font: font, color: n > 0 ? style.foreground : style.muted)
                count(n)
                if projects.filter.contains(name) {
                    style.line("✓", x: checkX, top: rect.minY, width: 16, height: rect.height, font: style.font(13, .bold), color: style.active, alignment: .center)
                }
            case .group:
                let box = NSBezierPath(roundedRect: icon.insetBy(dx: 0.75, dy: 0.75), xRadius: 3.25, yRadius: 3.25)
                if projects.grouped {
                    style.foreground.setFill(); NSBezierPath(roundedRect: icon, xRadius: 4, yRadius: 4).fill()
                    style.line("✓", x: icon.minX, top: icon.minY, width: 16, height: 16, font: style.font(11, .bold), color: style.onForeground, alignment: .center)
                } else { box.lineWidth = 1.5; Theme.muted.setStroke(); box.stroke() }
                style.line("Agrupar por proyecto", x: textX, top: rect.minY, width: checkX - textX, height: rect.height, font: font, color: style.foreground)
            case .settings:
                style.line("Editar proyectos en Ajustes…", x: textX, top: rect.minY, width: checkX - textX, height: rect.height, font: font, color: style.muted)
            }
        }
        // Separators (hair, margin 4 6) and the footer with its top hair line.
        let all = rows
        style.track.setFill()
        NSRect(x: Self.padding + 6, y: all[0].1.maxY + 4, width: bounds.width - 2 * Self.padding - 12, height: 1).fill()
        if let group = all.first(where: { $0.0 == .group }) {
            NSRect(x: Self.padding + 6, y: group.1.minY - 5, width: bounds.width - 2 * Self.padding - 12, height: 1).fill()
        }
        let footerTop = all.last!.1.maxY + 2
        NSRect(x: Self.padding, y: footerTop, width: bounds.width - 2 * Self.padding, height: 1).fill()
        style.line("Clic: solo ese · ⌘ clic: añadir o quitar", x: Self.padding + 8, top: footerTop + 6, width: bounds.width - 2 * Self.padding - 16,
                   height: 13, font: style.font(11), color: style.muted)
    }

    override func accessibilityChildren() -> [Any]? {
        rows.map { row, rect -> NSAccessibilityElement in
            let element = NSAccessibilityElement()
            element.setAccessibilityParent(self); element.setAccessibilityFrameInParentSpace(rect)
            switch row {
            case .all: element.setAccessibilityRole(.menuItem); element.setAccessibilityLabel("Todos los proyectos, \(total)")
            case let .project(name):
                element.setAccessibilityRole(.checkBox); element.setAccessibilityLabel("\(name), \(counts[name] ?? 0)")
                element.setAccessibilityValue(projects.filter.contains(name) ? 1 : 0)
            case .group: element.setAccessibilityRole(.checkBox); element.setAccessibilityLabel("Agrupar por proyecto"); element.setAccessibilityValue(projects.grouped ? 1 : 0)
            case .settings: element.setAccessibilityRole(.menuItem); element.setAccessibilityLabel("Editar proyectos en Ajustes…")
            }
            return element
        }
    }
}

/// Takes the click outside the open menu: it closes the menu and nothing else.
final class TaskMenuCatcher: NSView {
    var onClose: () -> Void = {}
    override func mouseDown(with event: NSEvent) { onClose() }
    override func isAccessibilityElement() -> Bool { false }
}

/// Small line icons of the column (lucide layers and chevron-down), drawn in a flipped view.
enum TaskIcons {
    static func layers(in rect: NSRect, color: NSColor) {
        let s = rect.width / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        let path = NSBezierPath(); path.lineWidth = 2 * s; path.lineJoinStyle = .round; path.lineCapStyle = .round
        path.move(to: p(12, 2)); path.line(to: p(22, 7)); path.line(to: p(12, 12)); path.line(to: p(2, 7)); path.close()
        path.move(to: p(2, 12)); path.line(to: p(12, 17)); path.line(to: p(22, 12))
        path.move(to: p(2, 17)); path.line(to: p(12, 22)); path.line(to: p(22, 17))
        color.setStroke(); path.stroke()
    }
    static func chevron(in rect: NSRect, color: NSColor) {
        let path = NSBezierPath(); path.lineWidth = 1.6; path.lineJoinStyle = .round; path.lineCapStyle = .round
        path.move(to: NSPoint(x: rect.minX + rect.width * 0.2, y: rect.minY + rect.height * 0.35))
        path.line(to: NSPoint(x: rect.midX, y: rect.minY + rect.height * 0.7))
        path.line(to: NSPoint(x: rect.maxX - rect.width * 0.2, y: rect.minY + rect.height * 0.35))
        color.setStroke(); path.stroke()
    }
}
