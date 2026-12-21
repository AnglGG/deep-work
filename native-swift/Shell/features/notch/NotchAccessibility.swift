import AppKit

/// Keyboard use of the notch's controls. The panel becomes key only on purpose (the «Nueva tarea» field, VoiceOver,
/// keyboard navigation), never from a click, so a control takes focus only while the panel is key: then Tab and ⇧Tab walk
/// the visible controls in reading order (`ShellNotchView.keyViews`), Space or Return presses the focused one and Esc
/// folds the notch.
enum NotchKeyboard {
    /// Checks stand in for a key panel with it: a hidden fixture never becomes key. Nil in the app.
    static var keyOverride: ((NSWindow) -> Bool)?
    static func isKey(_ window: NSWindow?) -> Bool {
        guard let window else { return false }
        return window.isKeyWindow || keyOverride?(window) == true
    }
    static func accepts(_ view: NSView) -> Bool {
        isKey(view.window) && !view.isHiddenOrHasHiddenAncestor && ((view as? NSControl)?.isEnabled ?? true)
    }
    /// The focus ring shows only with the panel key, so a click never leaves one behind.
    static func showsFocus(_ view: NSView) -> Bool { isKey(view.window) && view.window?.firstResponder === view }
    /// Space, Return and Enter press a focused notch button.
    static func activate(_ button: NSButton, _ event: NSEvent) -> Bool {
        guard button.isEnabled, [" ", "\r", "\u{3}"].contains(event.charactersIgnoringModifiers ?? "") else { return false }
        button.performClick(nil); return true
    }
    /// Links `views` in a closed loop of `nextKeyView`, in order.
    static func chain(_ views: [NSView]) {
        guard let first = views.first else { return }
        for (view, next) in zip(views, views.dropFirst()) where view.nextKeyView !== next { view.nextKeyView = next }
        if views.last!.nextKeyView !== first { views.last!.nextKeyView = first }
    }
}

/// What the notch tells VoiceOver unasked: a circle's value when its task really changes and an origin's refusal. Checks
/// listen in place of posting (nil in the app).
enum NotchAnnouncer {
    static var heard: ((String) -> Void)?
    static var valueChanged: ((NSView) -> Void)?
    static func announce(_ text: String, from view: NSView) {
        if let heard { heard(text); return }
        NSAccessibility.post(element: view.window ?? view, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
    static func changed(_ view: NSView) {
        if let valueChanged { valueChanged(view); return }
        NSAccessibility.post(element: view, notification: .valueChanged)
    }
}

/// The open notch's tab (Bloque, Tareas): an icon button that joins the keyboard loop like the notch's other controls.
final class NotchTabButton: NSButton {
    override var acceptsFirstResponder: Bool { NotchKeyboard.accepts(self) }
    override var canBecomeKeyView: Bool { NotchKeyboard.accepts(self) }
    override var needsPanelToBecomeKey: Bool { false }
    override func keyDown(with event: NSEvent) { if !NotchKeyboard.activate(self, event) { super.keyDown(with: event) } }
}

/// A text the notch draws by hand, exposed to VoiceOver over the rect it is drawn in (view coordinates). A `press` makes it
/// a button (the collapsed session: it opens the notch).
final class NotchAccessibleText: NSAccessibilityElement {
    weak var view: NSView?
    var rect: NSRect = .zero
    var press: (() -> Void)?
    init(view: NSView, role: NSAccessibility.Role = .staticText) {
        self.view = view
        super.init()
        setAccessibilityRole(role)
    }
    func update(_ text: String, rect: NSRect) {
        self.rect = rect
        if accessibilityRole() == .staticText { if accessibilityValue() as? String != text { setAccessibilityValue(text) } }
        else if accessibilityLabel() != text { setAccessibilityLabel(text) }
    }
    var text: String { (accessibilityRole() == .staticText ? accessibilityValue() as? String : accessibilityLabel()) ?? "" }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityParent() -> Any? { view.flatMap { NSAccessibility.unignoredAncestor(of: $0) } }
    override func accessibilityFrame() -> NSRect {
        guard let view, let window = view.window else { return .zero }
        return window.convertToScreen(view.convert(rect, to: nil))
    }
    override func accessibilityPerformPress() -> Bool {
        guard let press else { return false }
        press(); return true
    }
}

extension ShellNotchView {
    /// Every key the notch answers, as its accessibility help: how to get in, walk, press, act on a task and leave.
    static let keyboardHelp = "Teclado: ⌘⇧B, o ⌃⌥B desde cualquier app, abre el notch con el foco en sus controles. "
        + "Tab y ⇧Tab recorren los controles; Espacio o Retorno pulsa el elegido. En el círculo de una tarea, Espacio la "
        + "completa o la reabre y S cambia el bloque a ella; en Tareas, ⌫ la borra (se puede deshacer). Esc pliega el notch."
    /// What the clock says, read aloud: «32:10 restantes», «32:10 restantes, en pausa», «5:00 de más», or the break.
    var accessibleClock: String {
        let p = state.presentation
        if let rest = p.rest { return "Descanso · " + rest }
        let counts = p.overtime ? "de más" : p.mode == "stopwatch" ? "transcurridos" : "restantes"
        return p.clock + " " + counts + (p.phase == "paused" ? ", en pausa" : "")
    }
    /// The collapsed session, read as one button: «Conectar pagos con Stripe, 32:10 restantes».
    var accessibleSession: String { [blockTitleText, accessibleClock].filter { !$0.isEmpty }.joined(separator: ", ") }
    /// Left wing of a notice.
    var noticeTextRect: NSRect { NSRect(x: 14, y: (bounds.height - 16) / 2, width: ShellNotchState.nudgeWing - 18, height: 18) }

    /// The collapsed notch reads as one button; nil when it is open, hidden, or a notice splits it into its parts.
    var collapsedAccessibilityLabel: String? {
        guard !state.isOpen, state.present, !state.nudging else { return nil }
        if state.sessionActive { return accessibleSession }
        if state.presentation.phase == "finished" { return "Bloque terminado, " + state.presentation.worked }
        if state.resting { return "Deep Work: tareas de hoy" }
        return nil
    }
    /// VoiceOver's press on the collapsed notch: open it, as hovering does (a finished session opens its review instead).
    func accessibilityOpen() -> Bool {
        if state.presentation.phase == "finished" && !state.sessionActive { action(.show); return true }
        guard state.sessionActive || state.resting else { return false }
        state.expanded = true; geometryChanged(); return true
    }
    func accessibilityFold() -> Bool {
        guard state.isOpen else { return false }
        state.expanded = false; geometryChanged(); return true
    }

    func accessibleText(_ key: String, role: NSAccessibility.Role = .staticText) -> NotchAccessibleText {
        if let element = accessibleTexts[key] { return element }
        let element = NotchAccessibleText(view: self, role: role)
        accessibleTexts[key] = element
        return element
    }
    private func text(_ key: String, _ value: String, _ rect: NSRect) -> NotchAccessibleText {
        let element = accessibleText(key); element.update(value, rect: rect); return element
    }
    private func visible(_ view: NSView?) -> NSView? { view.flatMap { $0.isHidden ? nil : $0 } }

    /// Everything VoiceOver reads in the notch, in reading order: hand-drawn texts as static texts over the rects they are
    /// drawn in, between the real buttons.
    var accessibleChildren: [Any] {
        guard collapsedAccessibilityLabel == nil, state.present || state.isOpen else { return [] }
        var items: [Any] = []
        if state.noticeInWings {
            items.append(text("notice", state.notice ?? "", noticeTextRect))
            if state.sessionActive {
                let open = accessibleText("session", role: .button)
                open.press = { [weak self] in _ = self?.accessibilityOpen() }
                open.update(accessibleSession, rect: NSRect(x: ShellNotchState.nudgeWing, y: 0,
                    width: max(0, bounds.width - 2 * ShellNotchState.nudgeWing), height: bounds.height))
                items.append(open)
            }
            items += [visible(buttons["snooze"]), visible(buttons["noticeUndo"])].compactMap { $0 }
            return items
        }
        guard state.isOpen else { return [] }
        if state.tabsEnabled {
            items += state.tabs.compactMap { visible(tabButtons[$0]) }
            if state.sessionActive && state.shownTab == .block {
                items.append(text("status", blockStatus.text, blockStatusRect))
                items += [visible(buttons["more"])].compactMap { $0 }
                if !blockContextText.isEmpty { items.append(text("context", blockContextText, blockContextRect)) }
                items.append(text("title", blockTitleText, blockTitleRect))
                items.append(text("clock", accessibleClock, blockClockRect.union(blockCountsRect)))
                items += ["toggle", "extend", "finish"].compactMap { visible(buttons[$0]) }
                items += blockChecks.filter { !$0.isHidden }
                if let list = blockList, !list.isHidden, list.rows.overflow > 0 {
                    items.append(text("blockOverflow", "+\(list.rows.overflow) más en Deep Work", convert(list.rows.overflowRect, from: list.rows)))
                }
                if let more = visible(buttons["moreTasks"]) {
                    if more.accessibilityRole() == .staticText { items.append(text("moreText", (more as? NotchTextButton)?.text ?? "", more.frame)) }
                    else { items.append(more) }
                }
                if let undo = feed.undo, let pill = visible(buttons["blockUndo"]) {
                    items.append(text("undo", NotchUndoToast.text(undo), NotchUndoToast.textRect(in: blockUndoRect, pillLeft: pill.frame.minX)))
                    items.append(pill)
                } else if let next = feed.nextBlock { items.append(text("next", "Después · " + next, blockNextRect)) }
            } else {
                if state.sessionActive {
                    let row = tabFrame(0), right = contentLeft + contentWidth
                    items.append(text("summary", "Bloque, " + accessibleClock, NSRect(x: right - 200, y: row.midY - 8.5, width: 200, height: 17)))
                }
                if let tasksView, !tasksView.isHidden { items += tasksView.accessibleChildren }
                if let keepAwakeView, !keepAwakeView.isHidden { items += keepAwakeView.accessibleChildren }
            }
        } else if state.sessionActive {
            let top = blockTop
            items.append(text("clock", accessibleClock, NSRect(x: 22, y: top + 28, width: 78, height: 39)))
            items.append(text("title", state.presentation.objective, NSRect(x: 118, y: top + 4, width: bounds.width - 140, height: 19)))
            items += ["toggle", "rest", "finish"].compactMap { visible(buttons[$0]) }
        }
        return items
    }

    /// Where keyboard entry lands (`SystemNotchSurface.focusControls`): «Pausar» in Bloque, else the first task's circle
    /// in Tareas, else the first control.
    var keyboardEntry: NSView? {
        let keys = keyViews
        if state.sessionActive && (!state.tabsEnabled || state.shownTab == .block), let toggle = buttons["toggle"], keys.contains(where: { $0 === toggle }) {
            return toggle
        }
        return keys.first { $0 is NotchCheck } ?? keys.first
    }
    /// The visible controls of the open notch in reading order, for Tab (`NotchKeyboard.chain`).
    var keyViews: [NSView] {
        guard state.isOpen else { return [] }
        var views: [NSView?] = state.tabsEnabled ? state.tabs.map { tabButtons[$0] } : []
        if !state.tabsEnabled || state.shownTab == .block {
            views += [buttons["more"], buttons["toggle"], buttons["extend"], buttons["rest"], buttons["finish"]]
            views += blockChecks.map { $0 }
            views += [buttons["moreTasks"], buttons["blockUndo"]]
        } else if let keepAwakeView, !keepAwakeView.isHidden {
            views += keepAwakeView.keyViews.map { $0 }
        } else if let tasksView, !tasksView.isHidden {
            views += tasksView.keyViews.map { $0 }
        }
        // A disabled control (a «y N más en Deep Work» with nothing to unfold) is no stop of the loop.
        return views.compactMap { visible($0) }.filter { ($0 as? NSControl)?.isEnabled ?? true }
    }
}

extension NotchTasksView {
    /// The list's controls in reading order: each row's circle, the «Hechas» fold, the field and «Deshacer». The bin and
    /// the switch stay out of the loop: on a focused row ⌫ and S do what they do (`NotchCheck.keyAction`).
    /// The rows' controls come first in the rows' own order (also those scrolled out of view, so Tab reaches them and brings
    /// them in), then the footer's.
    var keyViews: [NSView] {
        func controls(_ views: [NSView]) -> [NSView] {
            views.filter { !$0.isHidden && ($0 is NotchCheck || $0 is NSTextField || $0 === undoButton
                || ($0 is NSButton && !($0 is NotchTrash))) }
                .sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }
        }
        return controls(scroll.rows.subviews) + controls(subviews)
    }
    /// What VoiceOver reads in Tareas: its controls (each circle carries its task's title) and the undo toast's text right
    /// before its «Deshacer».
    var accessibleChildren: [Any] {
        var items: [Any] = keyViews
        if let notice = undoNotice, !undoButton.isHidden, let index = items.firstIndex(where: { ($0 as AnyObject) === undoButton }) {
            noticeText.update(NotchUndoToast.text(notice), rect: NotchUndoToast.textRect(in: noticeRect, pillLeft: undoButton.frame.minX))
            items.insert(noticeText, at: index)
        }
        return NSAccessibility.unignoredChildren(from: items + [trash, swap].filter { !$0.isHidden })
    }
}
