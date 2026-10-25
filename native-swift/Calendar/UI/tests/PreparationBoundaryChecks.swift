import AppKit
import Sessions
import CalendarDomain
@testable import CalendarUI

func preparationBoundaryChecks(_ checks: Checks) throws {
    let settings = MemorySettings(), service = Service(), clock = Clock()
    let sessions = try makeSessions(storage:MemorySessions(),clock:clock)
    let first = event(), next = event("Soon",offset:120,minutes:30)
    service.events = [first,next]
    let calendar = try controller(settings,service,sessions,clock); calendar.refresh()
    let view = CalendarPreparationView(controller:calendar,onDuration:{ _ in },onStart:{ _ in })
    view.useInlinePresentation()
    try checks.check("No invalid adjustment is offered when five-minute margin cannot fit", calendar.adjustedMinutes(before:next) == nil && view.controls[3].isHidden)
    service.events[1].hasOtherAttendees = true; calendar.refresh(); view.render()
    try checks.check("Unavailable adjustment and readonly move leave no empty action row", view.controls[3].isHidden && view.controls[4].isHidden && view.inlineHeight == 52)
}
