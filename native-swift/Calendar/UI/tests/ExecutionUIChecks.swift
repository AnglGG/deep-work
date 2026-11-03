import AppKit
import Sessions
import CalendarDomain
@testable import CalendarUI

func executionUIChecks(_ root: URL, _ checks: Checks) throws {
    for dark in [false, true] { for width in [420, 560, 740] {
        let storage = MemorySettings(), service = Service(), clock = Clock()
        let sessions = try makeSessions(storage: MemorySessions(), clock: clock)
        let calendar = try controller(storage, service, sessions, clock)
        let plan = event("Preparar propuesta con un título largo para comprobar la lectura", offset: -1800, minutes: 60)
        var next = event("Siguiente tarea", offset: 1800, minutes: 60); next.eventID = "next"
        service.events = [plan, next]; calendar.refresh()
        let screen = CalendarScreen(controller: calendar, size: NSSize(width: width, height: width == 420 ? 520 : 660), dark: dark, presentationNow: { Date(timeIntervalSince1970: clock.now/1000) }) { choice in
            try sessionPreparation(for: sessions)!.startPrepared(calendar.preparedSession(choice.plannedEvent, fromSchedule: true, minutes: choice.minutes, until: choice.limitEvent))
        }
        let window = NSWindow(contentRect: screen.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = screen; window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        screen.selected = plan; screen.render()
        screen.buttons["start-plan"]!.performClick(nil); screen.layoutSubtreeIfNeeded()
        try checks.check("Late start offers full or fixed deadline \(width)", screen.startChoice != nil && sessions.snapshot().active == nil)
        try snapshot(screen, root.appendingPathComponent("execution-choice-\(dark)-\(width).png"))
        screen.startChoice!.fit.performClick(nil)
        try checks.check("Choosing deadline starts linked session \(width)", sessions.snapshot().active?.deadline == clock.now+1800000 && screen.startChoice == nil)
        clock.now += 600000; try sessions.pause(); clock.now += 1200000; try sessions.tick(); screen.render()
        try checks.check("Deadline completes plan despite paused session \(width)", screen.plansByKey[plan.planKey]?.outcome == "complete")
        screen.buttons["summary"]!.performClick(nil); screen.layoutSubtreeIfNeeded()
        try checks.check("Summary is visible and reuses real records \(width)", screen.daySummary != nil && screen.scroll.isHidden && screen.daySummary!.subviews.compactMap { $0 as? NSTextField }.contains { $0.stringValue.contains("10 min efectivos") })
        try snapshot(screen, root.appendingPathComponent("execution-summary-\(dark)-\(width).png"))
        let summary = screen.daySummary!
        let outcome = summary.subviews.compactMap { $0 as? NSPopUpButton }.first!
        window.makeFirstResponder(outcome)
        outcome.selectItem(at: 2); summary.changed(outcome)
        try checks.check("Summary correction persists \(width)", calendar.plans().first { $0.key == plan.planKey }?.outcome == "partial")
        try checks.check("Summary preserves keyboard focus after correction \(width)", window.firstResponder === summary.subviews.compactMap { $0 as? NSPopUpButton }.first)
        let corrected = summary.subviews.compactMap { $0 as? NSPopUpButton }.first!
        summary.menuWillOpen(corrected.menu!)
        try calendar.updatePlan(plan, outcome: "complete"); screen.render()
        try checks.check("Summary keeps open menu stable during refresh \(width)", corrected.superview === summary && corrected.indexOfSelectedItem == 2)
        summary.menuDidClose(corrected.menu!); screen.render()
        let refreshed = summary.subviews.compactMap { $0 as? NSPopUpButton }.first!
        try checks.check("Summary catches up after menu closes \(width)", refreshed.indexOfSelectedItem == 1 && window.firstResponder === refreshed)
        screen.toggleSummary(); screen.render()
        try snapshot(screen, root.appendingPathComponent("execution-linked-\(dark)-\(width).png"))
        try checks.check("New surfaces stay hidden from desktop \(width)", !window.isVisible && !NSApp.isActive)
    }}
}
