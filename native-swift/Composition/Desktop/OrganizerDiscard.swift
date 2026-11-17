import AppKit
import AppShell
import Sessions
import TasksDomain

/// The notch's two destructive answers, both with «Deshacer» and no modal:
/// «Eliminar» in Bloque drops the running or paused session without recording any time (no record, so nothing for
/// history, the calendar, registro-*.json or the focus totals; the block's Google event is left as it is), and the
/// bin in Tareas deletes a task in its origin through the same write as the day review's «Borrar».
extension DesktopOrganizer {
    static let discardNotice = "Sesión eliminada"

    /// Undo restores the very record (see SessionDiscardReceipt): a paused session comes back with its exact time, a
    /// running one keeps counting from its own start as if «Eliminar» had not happened, so its segments and calendar
    /// link stay whole. The task link (`sessionTasks`) and focus switches are left in place for that reason.
    func discardSession(visible: TimeInterval = 8) {
        guard let shell else { return }
        let receipt: SessionDiscardReceipt
        do { receipt = try runtime.commands.discard() } catch { shell.notify("No hay ninguna sesión que eliminar."); return }
        let title = receipt.record.objective.isEmpty ? "Deep work" : receipt.record.objective
        let previous = shell.notchNotice
        let state = DiscardUndo()
        let hide: () -> Void = { [weak shell] in
            guard let shell, shell.notchNotice?.text == Self.discardNotice else { return }
            shell.showNotchNotice(previous)
        }
        let undo: () -> Void = { [weak self] in
            guard !state.settled, let self else { return }
            state.settled = true; hide()
            do { try self.runtime.commands.restore(receipt) }
            catch { self.shell?.notify("No se pudo deshacer: ya hay otra sesión en curso.") }
            self.render()
        }
        shell.offerUndo("«\(title)» eliminada sin guardar tiempo.") { undo() }
        shell.showNotchNotice(ShellNotchNotice(text: Self.discardNotice, fold: "Deshacer",
            onOpen: { [weak self] in hide(); self?.showWindow() }, onFold: { undo() }))
        DispatchQueue.main.asyncAfter(deadline: .now() + visible) { if !state.settled { hide() } }
        render()
    }

    /// The bin of a notch row: `answerOverdue(.delete)`'s write (edit → TaskWriteUnit → confirm, with its «Deshacer»).
    /// `settled` gets the origin's refusal, if any; the task then stays where it was.
    func deleteFromNotch(_ id: String, settled: @escaping (String?) -> Void) {
        guard let item = tasks.item(id: id) else { settled(nil); return }
        edit(id, [.delete]) { [weak self] stored in
            let refusal: String? = stored.map { unit in
                unit.writes.lazy.compactMap { write -> String? in
                    switch write.state { case .failed(let reason): reason; case .conflict: "cambió en el origen"; default: nil }
                }.first
            } ?? "no respondió"
            if let refusal {
                self?.shell?.notify("No se pudo borrar «\(item.title)» en \(OrganizerText.source(item)): \(refusal).")
            }
            settled(refusal.map { "No se pudo borrar: " + $0 })
            self?.render()
        }
    }
}

/// Whether the discard's «Deshacer» already ran (from the notch, the toast or ⌘Z): it runs once.
@MainActor final class DiscardUndo { var settled = false }
