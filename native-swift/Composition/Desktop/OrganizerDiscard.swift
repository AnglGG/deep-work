import AppKit
import AppShell
import Sessions
import TasksDomain

/// The notch's two destructive answers, both with «Deshacer» and no modal:
/// «Descartar» in Bloque drops the running or paused session without recording any time (no record, so nothing for
/// history, the calendar, registro-*.json or the focus totals; the block's Google event is left as it is), and the
/// bin in Tareas deletes a task in its origin through the same write as the day review's «Borrar».
extension DesktopOrganizer {
    static let discardNotice = "Bloque descartado"

    /// Undo restores the very record (see SessionDiscardReceipt): a paused session comes back with its exact time, a
    /// running one keeps counting from its own start as if «Descartar» had not happened, so its segments and calendar
    /// link stay whole. The task link (`sessionTasks`) and focus switches are left in place for that reason.
    func discardSession(visible: TimeInterval = 8) {
        guard let shell else { return }
        guard let record = runtime.sessions.snapshot().active else { shell.notify("No hay ninguna sesión que eliminar."); return }
        // The one from before the app was closed gives way to this one.
        discardLooked = true
        let receipt: SessionDiscardReceipt
        do {
            // On disk before it goes: its time is nowhere else.
            try keepDiscarded(SessionDiscardReceipt(record: record, at: now().timeIntervalSince1970 * 1000))
            receipt = try runtime.commands.discard()
        } catch { forgetDiscarded(record.id); shell.notify("No se ha podido descartar: \(error.localizedDescription)"); return }
        let previous = shell.notchNotice
        let state = DiscardUndo(), text = "«\(Self.title(receipt))» descartado: no se registró tiempo y el evento del calendario sigue."
        let hide: () -> Void = { [weak shell] in
            guard let shell, shell.notchNotice?.text == Self.discardNotice else { return }
            shell.showNotchNotice(previous)
        }
        let undo: () -> Void = { [weak self] in
            guard !state.settled, let self else { return }
            hide(); restore(receipt, state)
        }
        shell.offerUndo(text, id: state.id, own: true) { undo() }
        shell.showNotchNotice(ShellNotchNotice(text: Self.discardNotice, fold: "Deshacer",
            onOpen: { [weak self] in hide(); self?.showWindow() }, onFold: { undo() }))
        DispatchQueue.main.asyncAfter(deadline: .now() + visible) { if !state.settled { hide() } }
        render()
    }

    private static func title(_ receipt: SessionDiscardReceipt) -> String { receipt.record.objective.isEmpty ? "Deep work" : receipt.record.objective }
    private func restore(_ receipt: SessionDiscardReceipt, _ state: DiscardUndo) {
        shell?.dropUndo(state.id)
        let id = receipt.record.id, active = runtime.sessions.snapshot().active
        // Back already: there is nothing left to do.
        if active?.id == id || runtime.sessions.records().contains(where: { $0.id == id }) { state.settled = true; forgetDiscarded(id); return }
        do { try runtime.commands.restore(receipt); state.settled = true; forgetDiscarded(id) }
        catch {
            // Its time is not lost for having started another: it stays for when that one ends.
            shell?.offerUndo(active == nil ? "«\(Self.title(receipt))» no ha podido volver: \(error.localizedDescription) Vuelve a deshacer." :
                "«\(Self.title(receipt))» no puede volver con otra sesión en curso. Termínala y vuelve a deshacer.", id: state.id, own: true) { [weak self] in self?.restore(receipt, state) }
        }
        render()
    }

    private var discardedURL: URL { services.directory.appendingPathComponent("descartada.json") }
    private func keepDiscarded(_ receipt: SessionDiscardReceipt) throws {
        try FileManager.default.createDirectory(at: services.directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(receipt).write(to: discardedURL, options: .atomic)
    }
    /// Only that one: a later one may have taken its place.
    private func forgetDiscarded(_ id: String? = nil) {
        if let id, let data = try? Data(contentsOf: discardedURL), let kept = try? JSONDecoder().decode(SessionDiscardReceipt.self, from: data), kept.record.id != id { return }
        try? FileManager.default.removeItem(at: discardedURL)
    }
    /// The app was closed within the hour of discarding: once he is here, it can still be undone.
    func takeUpDiscarded() {
        guard !discardLooked, let shell, shell.windowVisible, shell.applicationActive, shell.notice.isEmpty else { return }
        discardLooked = true
        guard let data = try? Data(contentsOf: discardedURL) else { return }
        forgetDiscarded()
        guard let receipt = try? JSONDecoder().decode(SessionDiscardReceipt.self, from: data), now().timeIntervalSince1970 * 1000 - receipt.at < 3_600_000,
              // The app died before it went: it is still there.
              runtime.sessions.snapshot().active?.id != receipt.record.id, !runtime.sessions.records().contains(where: { $0.id == receipt.record.id }) else { return }
        // Until he takes it back or leaves it: closed again, it is offered again.
        try? keepDiscarded(receipt)
        let state = DiscardUndo()
        shell.offerUndo("Descartaste «\(Self.title(receipt))» \(sinceText(Date(timeIntervalSince1970: receipt.at / 1000))): no se registró su tiempo.", id: state.id, own: true) { [weak self] in self?.restore(receipt, state) }
    }

    /// The bin of a notch row: `answerOverdue(.delete)`'s write (edit → TaskWriteUnit → confirm, with its «Deshacer»).
    /// `settled` gets the origin's refusal, if any (the task then stays where it was), or, once deleted, the undo the
    /// notch offers in place. That undo and the window's are the same engine undo: whichever runs second does nothing.
    func deleteFromNotch(_ id: String, settled: @escaping (_ refusal: String?, _ undo: (() -> Void)?) -> Void) {
        guard let item = tasks.item(id: id) else { settled(nil, nil); return }
        edit(id, [.delete]) { [weak self] stored in
            // The same readable sentence as completing («Ya no existe en Notion», «Todoist no da permiso…»).
            let refusal = DesktopOrganizer.refusal(stored, source: OrganizerText.source(item))
            if let refusal { self?.shell?.notify("No se pudo borrar «\(item.title)»: \(refusal).") }
            var undo: (() -> Void)?
            if refusal == nil, let unitID = stored?.id {
                undo = { [weak self] in self?.shell?.dropUndo(UUID(uuidString: unitID)); Task { if let unit = await self?.tasks.undo(unitID: unitID) { self?.tellMissing(unit) }; self?.render() }; return }
            }
            settled(refusal.map { "No se pudo borrar: " + $0 }, undo)
            self?.render()
        }
    }
}

/// Whether the discard's «Deshacer» already ran (from the notch, the toast or ⌘Z): it runs once.
@MainActor final class DiscardUndo { let id = UUID(); var settled = false }
