import AppKit

/// A button that says what it does. AppKit lets the cell speak for it, and the cell only knows the picture: VoiceOver was
/// given «Circle» where the button had been told «Completar «Práctica 4»», without its role or its value.
open class SpokenButton: NSButton {
    open override func isAccessibilityElement() -> Bool { true }
    open override func accessibilityChildren() -> [Any]? { nil }
    /// What it was told to be; else what its cell knows it is (a radio, a box, a button that stays down).
    open override func accessibilityRole() -> NSAccessibility.Role? { super.accessibilityRole().flatMap { $0 == .unknown ? nil : $0 } ?? cell?.accessibilityRole() ?? .button }
    /// On or off; and of a button named apart from its words («Aviso»), its words («10 min antes»).
    open override func accessibilityValue() -> Any? {
        super.accessibilityValue() ?? cell?.accessibilityValue() ?? (title.isEmpty || title == accessibilityLabel() ? nil : title)
    }
    open override func accessibilityLabel() -> String? { super.accessibilityLabel() ?? (title.isEmpty ? toolTip : title) }
    open override func accessibilityPerformPress() -> Bool { guard isEnabled else { return false }; performClick(nil); return true }
}

/// The system's own controls with the two things the app adds to them: a closure for the press, and word of the focus
/// leaving (an editor saves when it leaves all of its controls). Their look, sizes, states and animations are AppKit's.
open class SystemButton: SpokenButton {
    public var handler: () -> Void
    public var onBlur: (() -> Void)?
    /// `symbol`: an SF Symbol before the title, or alone when there is none (then `label` names it).
    public init(_ title: String = "", symbol: String? = nil, size: NSControl.ControlSize = .large, label: String? = nil, handler: @escaping () -> Void = {}) {
        self.handler = handler
        super.init(frame: .zero)
        self.title = title; controlSize = size; font = .systemFont(ofSize: NSFont.systemFontSize(for: size))
        bezelStyle = .push; setButtonType(.momentaryPushIn)
        if let symbol { set(symbol: symbol) }
        target = self; action = #selector(fire)
        setAccessibilityLabel(label ?? title); if title.isEmpty { toolTip = label }
        sizeToFit()
    }
    public required init?(coder: NSCoder) { fatalError() }
    public func set(symbol: String) {
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        if title.isEmpty { borderShape = .circle }
    }
    /// The one action of a panel: the system's prominent button, on ↵ (or ⌘↵ where ↵ belongs to the text).
    @discardableResult public func prominent(command: Bool = false) -> Self {
        isProminent = true; keyEquivalent = "\r"; keyEquivalentModifierMask = command ? .command : []
        return self
    }
    private var isProminent = false { didSet { tint() } }
    /// Off, it is grey as any other: AppKit dims the words over a full tint until they cannot be read.
    open override var isEnabled: Bool { didSet { tint() } }
    /// White, not the system's accent: blue beside the sky's blue and the origin's own colour, it was one more of them.
    private func tint() { if isProminent { bezelColor = isEnabled ? Theme.text : nil; tintProminence = isEnabled ? .primary : .none } }
    /// No bezel until the pointer comes: an action inside a row or a card's bar.
    @discardableResult public func quiet() -> Self { bezelStyle = .accessoryBarAction; showsBorderOnlyWhileMouseInside = true; return self }
    @objc private func fire() { handler() }
    /// The width the title and the symbol need, whole.
    public var fittingWidth: CGFloat { ceil(intrinsicContentSize.width) }
    // Reached with ⇥ whatever «Navegación con el teclado» says in Ajustes del Sistema: the editors are filled in with the keyboard.
    open override var acceptsFirstResponder: Bool { isEnabled && !isHidden }
    open override var canBecomeKeyView: Bool { isEnabled && !isHiddenOrHasHiddenAncestor }
    open override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder(); if resigned { onBlur?() }
        return resigned
    }
}

/// The keyboard focus in the views the app draws itself. A control (the date, a button) and the calendar show the system's
/// own ring; what is also chosen with a click (a task's row, a field, a card's row) has this one outline.
public enum KeyboardFocus {
    public static let width: CGFloat = 2
    /// Whole inside `rect`, so nothing cuts it, its corners concentric with the shape's own `radius`.
    public static func outline(_ rect: NSRect, radius: CGFloat, color: NSColor = Theme.accent) {
        let path = NSBezierPath(continuousRect: rect.insetBy(dx: width / 2, dy: width / 2), radius: radius - width / 2)
        path.lineWidth = width; color.setStroke(); path.stroke()
    }
    /// ⇥ or ⇧⇥ is what is moving the focus now (not a click, nor the window or a card opening or closing).
    public static var tabbing: Bool { NSApp.currentEvent.map { $0.type == .keyDown && $0.keyCode == 48 } ?? false }
}

/// The system's scroll view, which says when the room for its content changes width: a bar that is always in sight (a mouse is
/// plugged in, or «Mostrar siempre») takes its own, also with everything already laid out.
public final class SystemScrollView: NSScrollView {
    public var onRoom: () -> Void = {}
    private var room: CGFloat = 0
    public override func tile() {
        super.tile()
        guard contentSize.width != room else { return }
        room = contentSize.width; onRoom()
    }
}

/// A view of the app in the system's popover: its glass, its arrow, its way of closing with a click elsewhere or esc.
/// Only a window on screen can have one: in the checks' windows, never ordered in, `show` answers false and the owner lays
/// the same view over its own.
public final class SystemPopover: NSObject, NSPopoverDelegate {
    private let popover = NSPopover(), content: NSView
    /// It closed, whoever closed it.
    private var onClose: (() -> Void)?
    private var closed = false, waiting: NSRect?
    public init(_ content: NSView, behavior: NSPopover.Behavior = .semitransient, onClose: @escaping () -> Void) {
        self.content = content; self.onClose = onClose
        super.init()
        popover.behavior = behavior; popover.delegate = self; popover.appearance = NSAppearance(named: .darkAqua)
    }
    /// Its owner keeps it before showing it: opening moves the keyboard, and what that sets off may already close it.
    @discardableResult public func show(beside rect: NSRect, of host: NSView, edge: NSRectEdge) -> Bool {
        guard host.window?.isVisible == true else { return false }
        let controller = NSViewController(); controller.view = content
        popover.contentViewController = controller; popover.contentSize = content.frame.size
        popover.show(relativeTo: rect.intersection(host.bounds).isEmpty ? host.bounds : rect.intersection(host.bounds), of: host, preferredEdge: edge)
        // AppKit ignores a close that arrives while it opens: it would stay on screen with nothing in it.
        if closed { popover.close() } else if let waiting { self.waiting = nil; follow(waiting) }
        return true
    }
    public var isShown: Bool { popover.isShown }
    /// The content changed size, or what it points at moved.
    public func follow(_ rect: NSRect? = nil) {
        if popover.contentSize != content.frame.size { popover.contentSize = content.frame.size }
        // Until it is on screen AppKit has no window to move, and throws: it goes there as soon as it opens.
        guard popover.isShown else { waiting = rect ?? waiting; return }
        if let rect, popover.positioningRect != rect { popover.positioningRect = rect }
    }
    /// Closed by its owner: `onClose` does not run.
    public func close() { onClose = nil; closed = true; popover.close() }
    public func popoverDidClose(_ notification: Notification) { let run = onClose; onClose = nil; run?() }
}
