import AppKit

/// Free time (`DayGaps`): «1 h libre» under the pointer, and the slot of «¿Qué haces a las 13:00?» while it waits.
extension PlannerGrid {
    /// The free stretches still ahead of the visible days, half an hour or longer, from 8:00 (or now) to midnight.
    var gaps: [DateInterval] {
        guard offersGaps, state.mode != .week else { return [] }
        return geometry.days.indices.flatMap { state.gaps(from: geometry.days[$0], to: geometry.dayEnd($0)) }
    }
    func gap(at point: NSPoint) -> DateInterval? {
        guard gesture == nil, draft == nil, dropTime == nil, point.x < geometry.right, placement(at: point) == nil, let slot = geometry.time(at: point) else { return nil }
        let instant = geometry.instant(day: slot.day, y: point.y)
        return gaps.first { $0.start <= instant && instant < $0.end }
    }
    func gapRect(_ gap: DateInterval) -> NSRect? {
        guard let day = geometry.dayIndex(gap.start) else { return nil }
        let span = geometry.itemSpan(day)
        return geometry.box(gap.start, gap.end, day: day, x: span.x, width: span.width, minimum: PlannerGeometry.minimumHeight)
    }
    static func question(_ slot: DateInterval, _ calendar: Calendar) -> String { "¿Qué haces a " + (calendar.component(.hour, from: slot.start) == 1 ? "la " : "las ") + PlannerText.clock(slot.start, calendar) + "?" }
    /// Where `drawGaps` paints, if anywhere.
    var gapMark: NSRect? { (composing == nil ? picking.flatMap(gapRect) : nil) ?? hoveredGap.flatMap(gapRect) }
    func drawGaps() {
        if composing == nil, let slot = picking, let rect = gapRect(slot) {
            drawSky(rect, from: slot.start)
            let font = rect.height < 30 ? PlannerText.narrowFont : PlannerText.titleFont, text = PlannerText.ellipsized(Self.question(slot, state.calendar), width: rect.width - 32, font: font)
            PlannerText.draw(text, x: rect.minX + 16, top: rect.height < 36 ? rect.minY : rect.minY + 8, height: rect.height < 36 ? rect.height : PlannerText.titleLine,
                             font: font, color: PlannerPalette.ink(on: geometry.hour(y: rect.minY + 14)))
            return
        }
        guard let gap = hoveredGap, let rect = gapRect(gap) else { return }
        palette.gap.setFill(); NSBezierPath(continuousRect: rect, radius: rect.height < 30 ? 9 : 14).fill()
        let text = PlannerText.duration(PlannerText.minutes(gap.start, gap.end)) + " libre"
        PlannerText.draw(text, x: rect.midX - PlannerText.width(text, PlannerText.subFont) / 2, top: rect.minY, height: rect.height, font: PlannerText.subFont, color: palette.muted)
    }
    /// VoiceOver: one action on the calendar per free stretch.
    func nameGaps() {
        setAccessibilityCustomActions(gaps.map { gap in
            NSAccessibilityCustomAction(name: Self.question(gap, state.calendar) + " " + PlannerText.duration(PlannerText.minutes(gap.start, gap.end)) + " libre") { [weak self] in
                if let fn = self?.onGapAt { fn(gap, gap.start) } else { self?.onGap(gap) }
                return true
            }
        })
    }
}

extension PlannerState {
    /// Free stretches of the day `day`…`dayEnd` still ahead, in order.
    public func gaps(from day: Date, to dayEnd: Date) -> [DateInterval] {
        let open = calendar.date(bySettingHour: PlannerGeometry.dayStart, minute: 0, second: 0, of: day) ?? day
        let minute = calendar.dateInterval(of: .minute, for: now)?.start ?? now
        let from = max(open, minute)
        guard from < dayEnd else { return [] }
        return DayGaps.free(in: items.filter { $0.kind != .session }.map { DaySlot(id: $0.id, start: $0.start, end: $0.occupiedEnd) }, from: from, to: dayEnd)
    }
    /// Where a tapped task lands at or after `date` that day: an hour, or what the gap has.
    public func slot(after date: Date) -> DateInterval? {
        let day = calendar.startOfDay(for: date)
        guard let end = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
        return DayGaps.place(in: gaps(from: day, to: end), after: date)
    }
}
