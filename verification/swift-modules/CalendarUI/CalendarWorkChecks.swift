import AppKit
import Sessions
import CalendarDomain
@testable import CalendarUI

final class CountingReading: SessionsReading {
    let owner: any SessionsAPI
    var recordsRead = 0
    init(_ owner: any SessionsAPI) { self.owner = owner }
    func records() -> [SessionRecord] { recordsRead += 1; return owner.records() }
    func snapshot() -> SessionSnapshot { owner.snapshot() }
}

func calendarWorkChecks(_ checks: Checks) throws {
    let storage = MemorySettings(), service = Service(), clock = Clock()
    let sessions = try makeSessions(storage: MemorySessions(), clock: clock), reading = CountingReading(sessions)
    service.events = [event()]
    let controller = try CalendarController(storage: storage, deletions: storage, service: service,
        reading: reading, metadata: sessions, clock: { Date(timeIntervalSince1970: clock.now/1000) })
    controller.refresh()
    let screen = CalendarScreen(controller: controller)
    let window = NSWindow(contentRect: screen.bounds, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = screen
    screen.layoutSubtreeIfNeeded(); screen.needsLayout = false; screen.needsDisplay = false
    let displayWasDirty = screen.needsDisplay
    screen.reservesCompletionBand = false
    try checks.check("Equal completion band assignment does not invalidate layout or display", !screen.needsLayout && screen.needsDisplay == displayWasDirty)
    screen.reservesCompletionBand = true
    try checks.check("Changed completion band invalidates layout and display", screen.needsLayout && screen.needsDisplay)
    screen.layoutSubtreeIfNeeded()
    let previous = screen.scroll.frame
    screen.reservesCompletionBand = false; screen.layoutSubtreeIfNeeded()
    try checks.check("Changed completion band reclaims its real height", screen.scroll.frame.height == previous.height + 32)
    reading.recordsRead = 0; screen.layoutControls()
    try checks.check("One calendar layout reads plans and conflicts once each", reading.recordsRead == 2)
    screen.isHidden = true; reading.recordsRead = 0; screen.needsLayout = true; screen.layoutSubtreeIfNeeded()
    try checks.check("Hidden calendar layout performs no plan reads", reading.recordsRead == 0)
    screen.isHidden = false; screen.render(); screen.layoutSubtreeIfNeeded()
    try checks.check("Showing calendar refreshes its current plans", screen.buttons["choose"]?.isEnabled == true)
    try checks.check("Work checks never show or activate their window", !window.isVisible && !NSApp.isActive)
}
