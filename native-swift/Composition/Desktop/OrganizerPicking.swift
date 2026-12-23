import AppKit
import PlannerUI

/// «¿Qué haces a las 13:00?». Pressing free time lights an hour of it on the day and the column asks (`column.filling`);
/// the task chosen there lands in it and the question moves on to the next free time of that day. Esc leaves.
extension DesktopOrganizer {
    func connectPicking() {
        let planner = screen.planner, column = screen.column
        planner.onGap = { [weak self] in self?.startPicking($0) }
        planner.onPickCancel = { [weak self] in self?.stopPicking() }
        column.onPick = { [weak self] in self?.pick($0) }
        column.onCancelFilling = { [weak self] in self?.stopPicking() }
    }
    func startPicking(_ gap: DateInterval) {
        guard canPlan else { calendarSetup(); return }
        ask(after: gap.start)
    }
    func stopPicking() { picking = nil }
    func pick(_ id: String) {
        guard let slot = picking, let item = tasks.item(id: id), !item.completed else { return }
        createBlock(title: item.title, start: slot.start, end: slot.end, taskID: id)
        ask(after: slot.end)
    }
    /// The next free slot at or after `date` that day; none left: the question ends.
    private func ask(after date: Date) { picking = screen.planner.state.slot(after: date) }
}
