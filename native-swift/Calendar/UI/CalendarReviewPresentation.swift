import AppKit

extension CalendarScreen {
    var reviewPlan: CalendarPlan? {
        reviewPlan(in: controller.plans())
    }
    func reviewPlan(in entries: [CalendarPlan]) -> CalendarPlan? {
        if let selected { return entries.first { $0.key == selected.planKey } }
        let finished = finishedPlanKeys()
        return entries.reversed().first { finished.contains($0.key) && $0.outcome == nil }
            ?? entries.first { $0.priority && $0.outcome == nil && (CalendarDates.parse($0.event.end) ?? .distantFuture) <= presentationNow() }
    }
    func drawReview(_ review: CalendarPlan) {
        let title = review.expectation.isEmpty ? "¿Has completado «" + review.event.title + "»?"
            : "¿Has terminado «" + review.expectation + "»?"
        style.text(title, in: NSRect(x: 32, y: bounds.height-footer-84, width: bounds.width-64, height: 30), size: 13, weight: .medium, wrap: true)
        style.text(CalendarFormat.feedback(review), in: NSRect(x: 32, y: bounds.height-footer-14, width: bounds.width-64, height: 18), size: 11, color: style.muted)
    }
}
