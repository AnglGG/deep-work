import AppKit

extension ShellHost {
    public func refresh(render: Bool = true) {
        let snapshot = reading.snapshot(), active = snapshot.active, records = reading.records()
        if let active { completionID = nil; completionDeadline = nil; lastActiveID = active.id }
        else if ["running", "paused"].contains(presentation.phase) {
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
        presentation = ShellPresentation(phase: phase, clock: overtime.map { "+" + ShellFormatting.clock($0, stopwatch: true) } ?? ShellFormatting.clock(ms, stopwatch: mode == "stopwatch"),
            objective: active?.objective.isEmpty == false ? active!.objective : "Deep work",
            worked: ShellFormatting.worked(completion?.elapsedMs ?? snapshot.elapsedMs), mode: mode)
        if let active {
            let worked = ShellFormatting.clock(snapshot.elapsedMs, stopwatch: true)
            let planned = active.overtimeFromMs ?? (mode == "stopwatch" ? nil : active.targetMs)
            presentation.progress = planned.map { worked + " de " + ShellFormatting.clock($0, stopwatch: true) } ?? worked
            presentation.fraction = planned.map { $0 > 0 ? min(1, snapshot.elapsedMs / $0) : 1 }
            presentation.planned = planned.map { ShellFormatting.worked($0) } ?? ""
            presentation.overtime = overtime != nil
        }
        for surface in surfaces { surface.update(presentation) }
        if render { view.needsLayout = true; view.needsDisplay = true }
        reconcilePulse()
    }
    public func notify(_ text: String, expiresAfter seconds: Double? = nil) {
        noticeDeadline = seconds.map { clock.now + $0 * 1000 }; undoAction = nil; noticeUndoes = true; noticeStep = nil
        view.notice.stringValue = text; view.undoButton.isHidden = true; view.needsLayout = true
        reconcilePulse()
        // It is on screen a few seconds and nothing takes the focus there: VoiceOver is told.
        if !text.isEmpty { NotchAnnouncer.announce(text, from: view) }
    }
    /// What the notice says now, and whether it (or ⌘Z) still offers something.
    public var notice: String { view.notice.stringValue }
    public var offers: Bool { undoAction != nil }
    /// `id`: the place kept with `holdUndo` when the change was made, or the step whose notice says something new.
    /// `own`: it takes back nothing that is anywhere else, so what changes elsewhere does not make it stale.
    public func offerUndo(_ message: String, id: UUID? = nil, own: Bool = false, action: @escaping () throws -> Void) {
        // Forgotten while it waited for its answer: it is said, without a way back out of order.
        if let id, lateSteps.remove(id) != nil { notify(message, expiresAfter: 8); return }
        // Something newer was done while its answer came: it is said, and the button stays with the last thing done.
        if let id, undoSteps.contains(where: { $0.id == id }), undoSteps.last?.id != id { fillUndo(id, message, action: action); notify(message, expiresAfter: 8); return }
        let id = id ?? UUID()
        offer(message, button: "Deshacer", seconds: 8, id: id, action: action)
        if own, let place = undoSteps.firstIndex(where: { $0.id == id }) { undoSteps[place].own = true }
    }
    /// A change whose «Deshacer» comes with its answer keeps its place in the order from the moment it is made.
    /// The notice of the one before goes: pressed now, its «Deshacer» would take that one back and not this.
    public func holdUndo() -> UUID {
        if noticeUndoes, undoAction != nil { notify("") }
        let step = UndoStep(id: UUID(), message: "", action: nil)
        undoSteps.append(step); if undoSteps.count > 50 { undoSteps.removeFirst() }
        return step.id
    }
    /// The way back of a change kept in the order, without a notice: its answer has not come yet (also with no network), or a
    /// newer change took its notice.
    public func fillUndo(_ id: UUID?, _ message: String, action: (() throws -> Void)? = nil) {
        guard let place = undoSteps.firstIndex(where: { $0.id == id }) else { return }
        undoSteps[place].message = message; if let action { undoSteps[place].action = action }
    }
    /// A change with no way back (a series): ⌘Z says so instead of undoing the one before.
    /// `id`: its place, kept when it was made.
    @discardableResult public func blockUndo(_ reason: String, id: UUID? = nil) -> UUID {
        let step = UndoStep(id: id ?? UUID(), message: "", action: { throw NoWayBack(errorDescription: reason) })
        if let place = undoSteps.firstIndex(where: { $0.id == step.id }) { undoSteps[place] = step } else if !lateSteps.contains(step.id) { undoSteps.append(step) }
        return step.id
    }
    struct NoWayBack: LocalizedError { let errorDescription: String? }
    /// What it offered to undo did not happen: it leaves the order, and its notice goes.
    public func dropUndo(_ id: UUID?) {
        guard let id else { return }
        lateSteps.remove(id)
        undoSteps.removeAll { $0.id == id }
        if noticeStep == id { notify("") }
    }
    /// The notice on screen is that change's, and not one that came after.
    public func shows(_ id: UUID?) -> Bool { id != nil && noticeStep == id }
    /// Something changed elsewhere, or a change could not be taken back: ⌘Z never jumps over it to an older one.
    public func forgetUndo() {
        // With nothing after them: ⌘Z does not jump to one from before what is forgotten.
        let own = Array(undoSteps.suffix(from: undoSteps.lastIndex { !$0.own }.map { $0 + 1 } ?? 0))
        lateSteps.formUnion(undoSteps.dropLast(own.count).map(\.id)); undoSteps = own; if noticeUndoes, !own.contains(where: { $0.id == noticeStep }) { notify("") }
    }
    /// ⌘Z undoes `action` with no notice of the shell's own (the caller shows its toast, BloqueGestos 5); it keeps
    /// working after the toast goes, until the next notice.
    public func keepUndo(_ action: @escaping () throws -> Void) {
        notify(""); undoAction = action; noticeUndoes = true
    }
    /// A notice with one action button other than undo («Marcar hecha»). ⌘Z never runs it.
    public func offer(_ message: String, button: String, seconds: Double = 12, id: UUID = UUID(), action: @escaping () throws -> Void) {
        notify(message); undoAction = action; noticeUndoes = button == "Deshacer"; noticeDeadline = clock.now + seconds * 1000
        if noticeUndoes {
            noticeStep = id
            if let place = undoSteps.firstIndex(where: { $0.id == id }) { undoSteps[place] = UndoStep(id: id, message: message, action: action) }
            else { undoSteps.append(UndoStep(id: id, message: message, action: action)); if undoSteps.count > 50 { undoSteps.removeFirst() } }
        }
        view.undoButton.title = button; view.undoButton.setAccessibilityLabel(button)
        view.undoButton.isHidden = false; view.needsLayout = true; reconcilePulse()
    }
    public func undoNotice() {
        guard let undoAction else { return }
        let step = noticeStep
        undoSteps.removeAll { $0.id == step }
        // Its notice goes before it runs: what it offers in turn («Marcar hecha» → «Deshacer») stays.
        notify("")
        take(undoAction, step)
    }
    /// ⌘Z: the last thing done that has not been taken back; again, the one before.
    public func undoLast() {
        guard let step = undoSteps.last else {
            // Another button on screen («Marcar hecha») is not lost for it.
            if undoAction == nil || noticeUndoes { notify("No hay nada que deshacer.", expiresAfter: 4) }
            return
        }
        guard let action = step.action else { notify("Aún se está guardando. Prueba en un momento.", expiresAfter: 4); return }
        if step.id == noticeStep { undoNotice(); return }
        undoSteps.removeLast(); notify("Deshecho: " + step.message, expiresAfter: 4)
        take(action, step.id)
    }
    private func take(_ undo: () throws -> Void, _ step: UUID?) {
        do { try undo(); refresh(); content.refresh() }
        catch { forgetUndo(); if let step { lateSteps.insert(step) }; notify("No se ha podido deshacer. " + ((error as? LocalizedError)?.errorDescription ?? "Ha cambiado después."), expiresAfter: 8); refresh(); content.refresh() }
    }
    public func perform(_ intent: ShellAction) {
        do {
            switch intent {
            case .show: onShow()
            case .toggle:
                if reading.snapshot().active == nil { try commands.start(objective: "") }
                else if reading.snapshot().active?.phase == "running" { try commands.pause() }
                else { try commands.resume() }
            case .pause: if reading.snapshot().active?.phase == "running" { try commands.pause() }
            case .finish: try commands.finish(); onShow()
            default: try action(intent)
            }
            refresh(); content.refresh()
        } catch { failed(error) }
    }
}
