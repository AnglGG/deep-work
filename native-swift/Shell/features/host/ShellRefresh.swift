import AppKit

extension ShellHost {
    /// Local editor/toast changes affect layout and pulse demand, not session totals or status surfaces.
    public func sessionPresentationChanged() {
        view.needsLayout = true; view.needsDisplay = true
        reconcilePulse()
    }
    public func refresh(status: ShellStatus? = nil, render: Bool = true) {
        let snapshot = reading.snapshot(), active = snapshot.active, records = reading.records()
        let totals = dailyTotals.totals(records, revision: reading.recordsRevision, active: snapshot, now: clock.now)
        if let active { completionID = nil; completionDeadline = nil; lastActiveID = active.id }
        else if ["running", "paused"].contains(presentation.phase) || status?.phase == "finished" {
            // «Descartar» leaves no record: the previous one must not flash as this session's end.
            let own = lastActiveID == nil || records.first?.id == lastActiveID
            if own, completionID != records.first?.id {
                completionID = records.first?.id
                completionDeadline = completionID == nil ? nil : clock.now + 8000
            }
        }
        if let deadline = completionDeadline, clock.now >= deadline { completionDeadline = nil }
        let completion = completionDeadline == nil ? nil : records.first { $0.id == completionID }
        let phase = active?.phase ?? (completion != nil ? "finished" : "ready")
        let mode = active?.mode ?? snapshot.configuration.mode
        let ms = mode == "stopwatch" ? snapshot.elapsedMs : snapshot.remainingMs
        let overtime = active?.overtimeFromMs.map { snapshot.elapsedMs - $0 }
        if active?.phase != "paused" || restUntil.map({ clock.now >= $0 }) == true { restUntil = nil }
        presentation = ShellPresentation(phase: phase, clock: overtime.map { "+" + ShellFormatting.clock($0, stopwatch: true) } ?? ShellFormatting.clock(ms, stopwatch: mode == "stopwatch"),
            objective: active?.objective.isEmpty == false ? active!.objective : "Deep work",
            worked: ShellFormatting.worked(completion?.elapsedMs ?? snapshot.elapsedMs), mode: mode,
            today: "Hoy \(totals.0) min profundo · \(totals.1) min total")
        presentation.deepMinutes = totals.0
        if let active {
            let worked = ShellFormatting.clock(snapshot.elapsedMs, stopwatch: true), minutes = Int(snapshot.elapsedMs / 60000)
            let planned = active.overtimeFromMs ?? (mode == "stopwatch" ? nil : active.targetMs)
            presentation.progress = planned.map { worked + " de " + ShellFormatting.clock($0, stopwatch: true) } ?? worked
            presentation.fraction = planned.map { $0 > 0 ? min(1, snapshot.elapsedMs / $0) : 1 }
            presentation.progressMinutes = planned.map { "\(minutes) / \(Int($0 / 60000)) min" } ?? "\(minutes) min"
            presentation.planned = planned.map { ShellFormatting.worked($0) } ?? ""
            presentation.overtime = overtime != nil
            presentation.rest = restUntil.map { "quedan " + ShellFormatting.miniClock($0 - clock.now) }
        }
        if render {
            view.deepTotal = totals.0; view.total = totals.1
            view.mini.title = "\(phase == "paused" ? "En pausa · " : "")\(ShellFormatting.miniClock(ms))  \(presentation.objective)     Pausar →"
            view.mini.setAccessibilityLabel("Sesión activa, " + presentation.clock + ". Volver a Pausar")
            view.mini.isHidden = active == nil || destination == .session || view.singleScreen
        }
        for surface in surfaces { surface.update(presentation) }
        if render { view.needsLayout = true; view.needsDisplay = true }
        reconcilePulse()
    }
    public func notify(_ text: String, expiresAfter seconds: Double? = nil) {
        noticeDeadline = seconds.map { clock.now + $0 * 1000 }; undoAction = nil; noticeUndoes = true
        view.notice.stringValue = text; view.undoButton.isHidden = true; view.needsLayout = true
        reconcilePulse()
    }
    public func offerUndo(_ message: String, action: @escaping () throws -> Void) {
        offer(message, button: "Deshacer", seconds: 8, action: action)
    }
    /// ⌘Z undoes `action` with no notice of the shell's own (the caller shows its toast, BloqueGestos 5); it keeps
    /// working after the toast goes, until the next notice.
    public func keepUndo(_ action: @escaping () throws -> Void) {
        notify(""); undoAction = action; noticeUndoes = true
    }
    /// A notice with one action button other than undo («Marcar hecha»). ⌘Z never runs it.
    public func offer(_ message: String, button: String, seconds: Double = 12, action: @escaping () throws -> Void) {
        notify(message); undoAction = action; noticeUndoes = button == "Deshacer"; noticeDeadline = clock.now + seconds * 1000
        view.undoButton.title = button; view.undoButton.setAccessibilityLabel(button)
        view.undoButton.isHidden = false; view.needsLayout = true; reconcilePulse()
    }
    public func undoNotice() {
        guard let undoAction else { return }
        do { try undoAction(); notify(""); refresh(); content(destination).refresh() }
        catch { failed(error) }
    }
    public func perform(_ intent: ShellAction) {
        do {
            if slots.session.command(intent) {
                refresh(); content(destination).refresh(); return
            }
            switch intent {
            case .show:
                if view.singleScreen { onShow() } else { navigate(.session); onShow(); slots.session.focusPrimary() }
            case .toggle:
                if reading.snapshot().active == nil { try commands.start(objective: objective()) }
                else if reading.snapshot().active?.phase == "running" { try commands.pause() }
                else { try commands.resume() }
            case .pause: if reading.snapshot().active?.phase == "running" { try commands.pause() }
            case .rest:
                if reading.snapshot().active?.phase == "running" { try commands.pause() }
                if reading.snapshot().active?.phase == "paused" { restUntil = clock.now + Double(Self.restMinutes) * 60000 }
            case .finish: try commands.finish(); onShow()
            default: try action(intent)
            }
            refresh(); content(destination).refresh()
        } catch { failed(error) }
    }
}
