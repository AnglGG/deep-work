import Foundation
import AppShell
import CalendarDomain
import Sessions

/// The block in progress as the notch shows it: its checklist, what comes next today, «+15 min», and two quiet
/// notices in the notch: five minutes before its end («Quedan 5 min · +15 min») and when its time is up («Tiempo
/// cumplido · +15 min»). The session keeps counting past its target (overtime) until Ángel ends it.
extension DesktopOrganizer {
    /// The app died with a session running: it waits paused at the last moment counted, and he is told which, for the clock alone does not say it.
    func tellCut() {
        guard !cutTold, let shell, shell.windowVisible, shell.applicationActive, shell.notice.isEmpty else { return }
        cutTold = true
        guard let at = sessionLifecycle(for: runtime.sessions)?.cutShort, let active = runtime.sessions.snapshot().active else { return }
        let title = active.objective.isEmpty ? "Deep work" : active.objective
        shell.offer("La app se cerró de golpe \(sinceText(Date(timeIntervalSince1970: at / 1000))) y «\(title)» se quedó en pausa ahí: lo de después no está contado.", button: "Seguir", seconds: 20) { [weak self] in
            guard let self, runtime.sessions.snapshot().active?.id == active.id else { return }
            try runtime.commands.resume(); render()
        }
    }

    static let warningSeconds: TimeInterval = 300, extendMinutes = 15, noticeSeconds: TimeInterval = 60

    /// The tasks of a block in its order: its list, or the task it was created for.
    func checklist(_ event: CalendarEvent) -> [String] {
        let list = state.blockTasks[event.eventID]?.map(\.taskID) ?? []
        return list.isEmpty ? OrganizerPlan.taskID(url: event.url).map { [$0] } ?? [] : list
    }

    /// Every event known now (the visible range and what Google gave for other ranges), once each.
    var knownEvents: [CalendarEvent] {
        var seen = Set<String>(), result: [CalendarEvent] = []
        for event in reading.events + todayEvents + googleCache where seen.insert(event.eventID).inserted { result.append(event) }
        return result
    }

    /// «16:00 · Escribir memoria»: the next timed event of today after the block in progress (or after now).
    func nextBlockText() -> String? {
        let now = now(), running = runningBlock
        let after = max(now, running.flatMap { CalendarDates.parse($0.end) } ?? now)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
        let next = knownEvents.filter { !$0.allDay && $0.eventID != running?.eventID }
            .compactMap { event in CalendarDates.parse(event.start).map { (event, $0) } }
            .filter { $0.1 >= after && $0.1 < dayEnd }
            .min { $0.1 < $1.1 }
        guard let (event, start) = next else { return nil }
        let parts = calendar.dateComponents([.hour, .minute], from: start)
        return String(format: "%d:%02d", parts.hour ?? 0, parts.minute ?? 0) + " · " + Self.blockName(event, tasks)
    }

    /// Seconds left of the open timer (0 in overtime or with no session).
    func secondsLeft(_ record: SessionRecord) -> TimeInterval {
        guard record.mode == "timer" else { return 0 }
        let nowMs = now().timeIntervalSince1970 * 1000
        let running = record.phase == "running" ? max(0, min(nowMs, record.deadline ?? nowMs) - (record.since ?? nowMs)) : 0
        return max(0, record.targetMs - min(record.targetMs, record.elapsedMs + running)) / 1000
    }

    /// «+15 min»: the session gets a quarter of an hour more and its block in Google ends that much later.
    /// The own blocks in its way step aside, and one «Deshacer» takes the minutes and the pushes back.
    func extendRunningBlock(_ minutes: Int = DesktopOrganizer.extendMinutes) {
        guard let open = openSession else { return }
        stillHere()
        let block = runningBlock
        let left = secondsLeft(open), target = now().addingTimeInterval(left > 0 ? left : 0)
        do { try runtime.commands.addTime(minutes: minutes) } catch { shell?.notify("No se pudo alargar el bloque."); return }
        if endNoticeShown == open.id { endNoticeShown = nil }
        // With guests only the timer grows: its new end would be an email to each of them.
        if let block, block.ownedEditable, !block.staysPut, !block.recurrent, let end = CalendarDates.parse(block.end) {
            var fields = block
            // From the last end asked for (a refused or pending «+15» still counts): two presses always add 30 minutes.
            let effective = extendedEnds[block.eventID].flatMap { CalendarDates.parse($0.to) }.map { max($0, end) } ?? end
            fields.end = CalendarDates.text(max(effective, now()).addingTimeInterval(TimeInterval(minutes * 60)))
            // Until Google has the new end, its old one is not taken back into the timer (syncRunningBlockFromCalendar).
            // Noted before the plan changes: saving the plan redraws, and that redraw must already know.
            extendedEnds[block.eventID] = (from: extendedEnds[block.eventID]?.from ?? block.end, to: fields.end, pending: true)
            // Always update the session's plan; only write Google when the event does not hold worked time already.
            _ = replanSessions(from: block, to: fields, syncActive: false)
            let eventID = block.eventID, asked = fields.end
            let until = "Hasta las " + Self.clock(fields.end, calendar)
            clearEndNotice()
            if reading.worked[block.eventID] == nil && todayReading.worked[block.eventID] == nil {
                showExtendNotice(until + " · guardando")
                let answered: (Error?) -> Void = { [weak self] error in
                    guard let self, extendedEnds[eventID]?.to == asked else { return } // a later «+15» owns it now
                    // Confirmed: Google has the new end. Refused: the timer keeps its minutes, the old end stays ignored.
                    if error == nil { extendedEnds[eventID] = nil } else { extendedEnds[eventID]?.pending = false }
                    showExtendNotice(error == nil ? until : "Temporizador ampliado · Google sin actualizar", replacing: true)
                    render()
                }
                let queued = (try? runtime.calendar.updateInBackground(block, to: fields, done: answered)) ?? false
                if !queued {
                    do { try runtime.calendar.update(block, to: fields, scope: .this); answered(nil) }
                    catch { answered(error) }
                }
            } else {
                // Nothing is written to Google (the event keeps the worked time): only its old end is ignored.
                extendedEnds[eventID]?.pending = false
                showExtendNotice(until)
            }
        } else {
            clearEndNotice()
            showExtendNotice("+\(minutes) min")
        }
        let reached = target.addingTimeInterval(TimeInterval(minutes * 60))
        if let wall = shared(from: target, to: reached) { shell?.notify("Pisa «\(wall.title)»: \(staying(wall)) y no se mueve.") }
        scheduleEndWarning()
        render()
        if let block, let end = CalendarDates.parse(block.end), let plan = pushAfterRunning(from: end, until: reached) {
            rearrange(plan, notice: "+\(minutes) min.") { [weak self] in self?.shrinkRunningBlock(block, target: target) }
        } else if let step = shell?.holdUndo() {
            shell?.fillUndo(step, "+\(minutes) min.") { [weak self] in
                guard let self, openSession?.id == open.id else { throw CalendarFailure.conflict("Ese bloque ya no está en marcha.") }
                stillHere()
                if let block, block.ownedEditable, !block.recurrent { shrinkRunningBlock(block, target: target) }
                else if target > now() { try runtime.commands.retarget(endAtMs: target.timeIntervalSince1970 * 1000, objective: nil); scheduleEndWarning() }
                render()
            }
        }
    }
    /// «Deshacer» of a «+15 min» that pushed the day: the timer and the block end where they did.
    private func shrinkRunningBlock(_ before: CalendarEvent, target: Date) {
        guard openSession.flatMap(sessionBlock) == before.eventID else { return }
        extendedEnds[before.eventID] = nil
        if let current = event(before.eventID) ?? knownEvents.first(where: { $0.eventID == before.eventID }) {
            var fields = current; fields.end = before.end
            _ = replanSessions(from: current, to: fields, syncActive: false)
            if !current.staysPut, reading.worked[before.eventID] == nil, todayReading.worked[before.eventID] == nil {
                let done: (Error?) -> Void = { [weak self] error in if let error { self?.shell?.notify(error.localizedDescription) }; self?.render() }
                do { if try !runtime.calendar.updateInBackground(current, to: fields, done: done) { try runtime.calendar.update(current, to: fields) } } catch { done(error) }
            }
        }
        if target > now() { try? runtime.commands.retarget(endAtMs: target.timeIntervalSince1970 * 1000, objective: nil) }
        scheduleEndWarning()
    }

    /// Keeps the running session's timer and title in lockstep with its calendar block (resize, move, edit or Google sync).
    func syncRunningSession(to event: CalendarEvent) {
        guard let open = openSession else { return }
        let endMs = CalendarDates.parse(event.end).map { $0.timeIntervalSince1970 * 1000 }
        let explicit = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let linked = OrganizerPlan.taskID(url: event.url).flatMap { tasks.item(id: $0)?.title }?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = explicit.isEmpty ? linked : explicit
        let objective = title.isEmpty ? nil : title
        do {
            try runtime.commands.retarget(endAtMs: endMs, objective: objective)
            sync?.settled()
            if let end = endMs, end > now().timeIntervalSince1970 * 1000, endNoticeShown == open.id {
                endNoticeShown = nil
            }
            if let open = openSession, secondsLeft(open) > Self.warningSeconds { clearEndNotice() }
            scheduleEndWarning()
        } catch {}
    }

    /// When Google Calendar delivers a resized, moved or renamed version of the running block, adopt its new bounds
    /// and title into the open session so the notch stays in sync automatically.
    func syncRunningBlockFromCalendar() {
        guard let open = openSession, let plan = PlannedEvents.event(open) else {
            lastRemoteRunning.removeAll(); return
        }
        if let raw = reading.worked[plan.eventID] ?? todayReading.worked[plan.eventID] {
            let current = (end: raw.end, title: raw.title)
            let previous = lastRemoteRunning[plan.eventID]
            lastRemoteRunning[plan.eventID] = current
            // Only react when the remote event actually changed since last seen (never snap back during a local write).
            if let previous, previous.end == current.end && previous.title == current.title { return }
            guard open.phase == "running", let segment = open.segments?.last, segment.end == nil else { return }
            let writtenEnd = segment.provisionalEnd.flatMap(CalendarDates.parse)
            let remoteEnd = CalendarDates.parse(raw.end), planEnd = CalendarDates.parse(plan.end)
            // An end the app itself left there at a pause is not a change made elsewhere, even when it is first seen after resuming.
            let ownEnds = (open.segments ?? []).compactMap(\.end)
            let endChanged = !ownEnds.contains { Self.same($0, raw.end) } && remoteEnd.map { r in
                (writtenEnd.map { abs(r.timeIntervalSince($0)) >= 5 } ?? true)
                    && (planEnd.map { abs(r.timeIntervalSince($0)) >= 5 } ?? true)
            } ?? false
            let titleChanged = !raw.title.isEmpty && raw.title != open.objective && raw.title != plan.title
            // An end that «+15 min» left behind (old, optimistic, or refused and still pending) is not a change made elsewhere.
            let extendedAway = extendedEnds[plan.eventID].map { Self.same(raw.end, $0.from) || Self.same(raw.end, $0.to) || $0.pending } ?? false
            guard (endChanged && !extendedAway) || titleChanged else { return }
            var adopted = plan
            if endChanged && !extendedAway { adopted.end = raw.end }
            if titleChanged { adopted.title = raw.title; adopted.url = raw.url }
            _ = replanSessions(from: plan, to: adopted)
            return
        }
        guard let live = (reading.events + todayReading.events).first(where: { $0.planKey == plan.planKey || $0.eventID == plan.eventID }) else { return }
        // «+15 min» on its way to Google, or refused: neither the old end nor the optimistic copy reshapes the timer.
        // Another end, with nothing pending, is a change made elsewhere: it is adopted.
        if let extended = extendedEnds[live.eventID] {
            if Self.same(live.end, extended.from) || Self.same(live.end, extended.to) || extended.pending { return }
            extendedEnds[live.eventID] = nil
        }
        guard live.start != plan.start || live.end != plan.end || live.title != plan.title else { return }
        _ = replanSessions(from: plan, to: live)
    }

    static let warningText = "Quedan 5 min", doneText = "Tiempo cumplido"

    /// The same instant whatever way Google or the app wrote it («…T13:00:00.000Z» or «…T15:00:00+02:00»).
    static func same(_ a: String, _ b: String) -> Bool {
        guard let x = CalendarDates.parse(a), let y = CalendarDates.parse(b) else { return a == b }
        return abs(x.timeIntervalSince(y)) < 1
    }

    /// The answer to «+15 min» in the notch itself (never the window's toast, which keeps its «Deshacer»): «Hasta las
    /// 15:15 · guardando», then «Hasta las 15:15» or «… · Google sin actualizar». It leaves on its own.
    func showExtendNotice(_ text: String, replacing: Bool = false) {
        guard let shell else { return }
        if replacing, let current = shell.notchNotice?.text, !current.hasPrefix("Hasta las ") && !current.hasPrefix("+")
            && !current.hasPrefix("Temporizador ampliado") { return }
        if !replacing, shell.notchNotice != nil, shell.notchNotice?.text != Self.warningText, shell.notchNotice?.text != Self.doneText { return }
        shell.showNotchNotice(ShellNotchNotice(text: text, fold: "Vale", overSession: true,
            onOpen: { [weak self] in self?.showWindow() },
            onFold: { [weak self] in self?.shell?.showNotchNotice(nil) }))
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let shell = self?.shell, shell.notchNotice?.text == text else { return }
            shell.showNotchNotice(nil)
        }
    }

    /// «15:15» of a calendar time.
    static func clock(_ text: String, _ calendar: Calendar?) -> String {
        guard let date = CalendarDates.parse(text), let calendar else { return "" }
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    func clearEndNotice() {
        endNoticeHide?.cancel(); endNoticeHide = nil
        if shell?.notchNotice?.text == Self.warningText || shell?.notchNotice?.text == Self.doneText {
            shell?.showNotchNotice(nil)
        }
    }

    /// After every session change: the five-minute notice waits for its moment; the end notice shows once per session
    /// when its timer turns into overtime.
    func scheduleEndWarning() {
        endWarning?.cancel(); endWarning = nil
        guard let open = openSession, runningBlock != nil, open.phase == "running" else { clearEndNotice(); return }
        if open.overtimeFromMs != nil {
            if endNoticeShown != open.id { endNoticeShown = open.id; showEndNotice(Self.doneText) }
            return
        }
        let left = secondsLeft(open)
        guard left > Self.warningSeconds else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, let open = self.openSession, open.phase == "running", self.secondsLeft(open) <= Self.warningSeconds + 5 else { return }
            self.showEndNotice(Self.warningText)
        }
        endWarning = work
        DispatchQueue.main.asyncAfter(deadline: .now() + left - Self.warningSeconds, execute: work)
    }

    private func showEndNotice(_ text: String) {
        // Over nothing, over the five-minute notice, or over the answer to a «+15 min» (it was only saying the new end).
        guard let shell, shell.notchNotice == nil || shell.notchNotice?.text == Self.warningText
            || shell.notchNotice?.text.hasPrefix("Hasta las ") == true || shell.notchNotice?.text.hasPrefix("+") == true
            || shell.notchNotice?.text.hasPrefix("Temporizador ampliado") == true else { return }
        endNoticeHide?.cancel(); endNoticeHide = nil
        shell.showNotchNotice(ShellNotchNotice(text: text, fold: "+\(Self.extendMinutes) min", overSession: true,
            onOpen: { [weak self] in self?.showWindow() },
            onFold: { [weak self] in self?.extendRunningBlock() }))
        let hide = DispatchWorkItem { [weak self] in
            guard let shell = self?.shell, shell.notchNotice?.text == text else { return }
            shell.showNotchNotice(nil)
        }
        endNoticeHide = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.noticeSeconds, execute: hide)
    }
}
