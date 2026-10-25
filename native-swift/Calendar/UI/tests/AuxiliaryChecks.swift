import AppKit
import Sessions
import CalendarDomain
@testable import CalendarUI

func auxiliaryChecks(_ root:URL,_ checks:Checks)throws{
    try preparationBoundaryChecks(checks)
    for dark in [false,true]{for width in [560,420]{
        let settings=MemorySettings(),service=Service(),clock=Clock(),sessions=try makeSessions(storage:MemorySessions(),clock:Clock())
        let first=event(),next=event("Daily — Cutmax",offset:2700,minutes:30)
        service.events=[first,next];let calendar=try controller(settings,service,sessions,clock);calendar.refresh()
        var finishedPlans: Set<String> = []
        let review = CalendarScreen(controller: calendar, finishedPlanKeys: { finishedPlans })
        try checks.check("No finished plan means no automatic review", review.reviewPlan == nil)
        finishedPlans.insert(first.planKey)
        try checks.check("Zero-time finished plan is still reviewable", review.reviewPlan?.key == first.planKey && review.reviewPlan?.elapsedMs == 0)
        var prepared:PreparedCalendarStart?,duration=0
        let preparation=CalendarPreparationView(controller:calendar,dark:dark,onDuration:{duration=$0},onStart:{prepared=$0})
        preparation.frame.size.width=CGFloat(width-64)
        let agenda=CalendarAgendaView(controller:calendar,dark:dark,onStart:{prepared=$0});agenda.frame.size.width=CGFloat(width-64)
        let host=NSView(frame:NSRect(x:0,y:0,width:width,height:width==560 ? 660:520))
        host.wantsLayer=true;host.layer?.backgroundColor=CalendarStyle(dark:dark).background.cgColor
        let window=NSWindow(contentRect:host.bounds,styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false;window.contentView=host;window.appearance=NSAppearance(named:dark ? .darkAqua:.aqua)
        preparation.frame.origin=NSPoint(x:32,y:host.bounds.height-200);agenda.frame.origin=NSPoint(x:32,y:32)
        host.addSubview(preparation);host.addSubview(agenda)
        preparation.controls[3].performClick(nil)
        try checks.check("Preparation adjusts using five-minute margin",duration==40)
        preparation.controls[3].performClick(nil)
        try checks.check("Adjustment restores prior duration and attachment",duration==45 && !calendar.durationDetached)
        preparation.controls[3].performClick(nil)
        preparation.controls[0].performClick(nil)
        try checks.check("Preparation delivers revalidated normalized plan",prepared?.minutes==90 && prepared?.plannedEvent.occurrenceKey==first.occurrenceKey)
        preparation.controls[4].performClick(nil)
        let expectedCandidate=preparation.moveCandidate
        service.events[1].notes="External change during confirmation"
        preparation.controls[4].performClick(nil)
        try checks.check("Move confirmation revalidates captured occurrence",expectedCandidate?.occurrenceKey==next.occurrenceKey && service.events[1].start==next.start && !preparation.message.isEmpty)
        preparation.controls[3].performClick(nil)
        agenda.rows[0].kind.selectItem(at:1);agenda.rows[0].classify()
        try checks.check("Agenda native classification intent persists",calendar.workKind(first)=="shallow")
        agenda.refreshButton.performClick(nil)
        try checks.check("Agenda refresh retains independent ready state",calendar.agenda.status=="ready" && agenda.rows.count==2)
        try snapshot(host,root.appendingPathComponent("\(dark ? "dark":"light")-\(width)-preparation-agenda.png"))
        calendar.refresh()
        preparation.controls[4].performClick(nil);preparation.controls[4].performClick(nil)
        preparation.useInlinePresentation()
        preparation.onPresentationChange = {
            preparation.frame.size.height=preparation.inlineHeight;preparation.layoutSubtreeIfNeeded()
        }
        try checks.check("Inline preparation retains undo after overlap disappears",calendar.canUndoOverlap && !preparation.controls[5].isHidden && preparation.controls[5].frame.maxY <= preparation.bounds.height)
        preparation.controls[5].performClick(nil)
        try checks.check("Inline undo restores actual occurrence",!calendar.canUndoOverlap && service.events.contains{$0.start==next.start})
        preparation.render(); preparation.layoutSubtreeIfNeeded()
        try checks.check("Session inline removes overlap text, actions and reserved space", preparation.controls[3].isHidden && preparation.controls[4].isHidden && preparation.controls[3].frame.isEmpty && preparation.controls[4].frame.isEmpty && preparation.inlineHeight == (calendar.preparedEvent == nil ? 0 : 28))
        let eventsBefore = service.events
        preparation.controls[4].performClick(nil); preparation.controls[3].performClick(nil)
        try checks.check("Removed inline overlap actions cannot mutate through stale intents", service.events == eventsBefore && !preparation.confirmMove)
        try checks.check("Auxiliary surfaces remain hidden",!window.isVisible && !NSApp.isActive)
    }}
}
