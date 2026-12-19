import AppKit
@testable import DesktopComposition
@testable import AppShell

/// The organizer's empty 52 px bar acts as the title bar in the real window (fullSizeContentView): a double click
/// does what the system preference says and a press-drag moves the window; the bar's buttons keep their clicks.
/// Events go through the window's own hit testing (title bar views included) to the view that takes them, never
/// through the window server: the window stays hidden.
@MainActor func organizerTitleBarChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    try check("Title bar fixture starts", try fixture.start())
    let screen = fixture.organizer.screen
    guard let window = screen.window, let frame = window.contentView?.superview else { try check("The organizer sits in a window", false); return }
    var actions: [OrganizerScreen.TitleBarAction] = [], drags = 0, preference: String? = nil
    screen.titleBarPreference = { preference }
    screen.performTitleBar = { action, _ in actions.append(action) }
    screen.dragWindow = { _, _ in drags += 1 }
    func event(_ type: NSEvent.EventType, _ location: NSPoint, _ count: Int) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                           context: nil, eventNumber: 0, clickCount: count, pressure: 1)!
    }
    /// A press at a point of the screen, sent to whatever the window's hit testing finds there.
    @discardableResult func press(_ point: NSPoint, clicks: Int) -> NSView? {
        let location = screen.convert(point, to: nil)
        guard let target = frame.hitTest(location) else { return nil }
        for count in 1...clicks {
            target.mouseDown(with: event(.leftMouseDown, location, count))
            // Released outside every control so no button runs its action.
            target.mouseUp(with: event(.leftMouseUp, NSPoint(x: -100, y: -100), count))
        }
        return target
    }
    // Diseño B: the bar holds the title and, at times, the notice; the rest of it is empty title bar.
    func gapPoint() -> NSPoint { NSPoint(x: (screen.title.frame.maxX + screen.bounds.width - 16) / 2, y: OrganizerScreen.barHeight / 2) }
    let empty = gapPoint()
    try check("The empty bar's middle reaches the organizer through the title bar band", frame.hitTest(screen.convert(empty, to: nil)) === screen)
    press(empty, clicks: 2)
    try check("Double click on the empty bar zooms by default (unset preference); its first press starts a drag", actions == [.zoom] && drags == 1)
    actions = []; preference = "Maximize"; press(empty, clicks: 2)
    try check("«Maximize» zooms", actions == [.zoom])
    actions = []; preference = "Minimize"; press(empty, clicks: 2)
    try check("«Minimize» minimizes", actions == [.minimize])
    actions = []; preference = "None"; press(empty, clicks: 2)
    try check("«None» does nothing", actions == [.none])
    try check("TitleBarAction reads the system values", OrganizerScreen.TitleBarAction(preference: "Fill") == .zoom
        && OrganizerScreen.TitleBarAction(preference: nil) == .zoom && OrganizerScreen.TitleBarAction(preference: "No Action") == .none)
    preference = nil; actions = []; drags = 0
    press(empty, clicks: 1)
    try check("A single press on the empty bar drags the window", drags == 1 && actions.isEmpty)
    let barButtons = [screen.search, screen.today, screen.previous, screen.next, screen.settings, screen.theme, screen.segments] as [NSView]
    try check("Diseño B: no button of the old bar is on screen (search, today, ‹ ›, gear, theme, view switch)",
        barButtons.allSatisfy { $0.isHidden || $0.superview == nil })
    // A double click on the title zooms like the rest of a title bar (the title is text, not a control).
    actions = []; drags = 0
    press(NSPoint(x: screen.title.frame.midX, y: screen.title.frame.midY), clicks: 2)
    try check("Double click on the title zooms as the system title bar does", actions == [.zoom])
    actions = []; drags = 0
    screen.mouseDown(with: event(.leftMouseDown, screen.convert(NSPoint(x: empty.x, y: OrganizerScreen.barHeight + 4), to: nil), 2))
    try check("A double click under the bar is not a title bar click", actions.isEmpty && drags == 0)

    // The real zoom on the real (hidden) window: the production answer, not a recorder. performZoom works on a window
    // that was never ordered in; macOS zooms it to the visible frame of the screen its frame lies on and back.
    if let display = NSScreen.main ?? NSScreen.screens.first {
        let visible = display.visibleFrame
        let start = NSRect(x: visible.minX + 40, y: visible.minY + 40, width: max(960, visible.width * 0.6).rounded(),
                           height: max(600, visible.height * 0.6).rounded())
        window.setFrame(start, display: false)
        let before = window.frame
        OrganizerScreen.perform(.zoom, window)
        spin(timeout: 1) { window.frame != before }
        let zoomed = window.frame
        try check("Zoom changes the hidden window's frame to fill the screen's visible area (\(before) → \(zoomed), \(visible))",
            zoomed != before && window.isZoomed && zoomed.width >= visible.width - 2 && zoomed.height >= visible.height - 2
                && visible.insetBy(dx: -1, dy: -1).contains(zoomed))
        OrganizerScreen.perform(.zoom, window)
        spin(timeout: 1) { window.frame == before }
        try check("Zoom again returns it to the frame it had (\(window.frame))", window.frame == before && !window.isZoomed)
        // Through the bar itself: a double click with the system's default runs the same zoom.
        screen.performTitleBar = OrganizerScreen.perform
        func pressGap() throws {
            screen.layoutSubtreeIfNeeded()
            let gap = gapPoint()
            try check("Room to drag remains after resizing", frame.hitTest(screen.convert(gap, to: nil)) === screen)
            press(gap, clicks: 2)
        }
        try pressGap()
        spin(timeout: 1) { window.frame != before }
        try check("A double click on the empty bar zooms the real window (\(window.frame))", window.frame != before && window.isZoomed)
        try pressGap()
        spin(timeout: 1) { window.frame == before }
        try check("…and a second double click restores it", window.frame == before)
    } else {
        try check("No screen to zoom on (headless): the zoom frames are not measured here", true)
    }
    try check("Title bar fixture stays hidden", !window.isVisible)
}
