import AppKit
import AppShell
import SoundDomain

extension DesktopApplication {
    func route(_ action: ShellAction) throws {
        switch action {
        case .sound: confirmSoundSession(); try sound.toggle()
        case .previous: try sound.move(-1)
        case .next: try sound.move(1)
        case .source(let id): if let kind = SoundKind(rawValue: id) { try sound.choose(kind) }
        case .track(let id): try sound.selectTrack(id)
        case .volume(let value): try sound.setVolume(Double(value))
        case .undo:
            if shell.destination == .calendar { try runtime.calendar.undo(); calendar.render() }
            else { history.undoLastChange() }
        case .agenda: shell.navigate(.session); sessionContext.showAgenda()
        default: try systemAction(action)
        }
    }
    public func start() throws {
        try runtime.commands.recoverReview()
        do { try runtime.replay() } catch { runtime.onError(error) }
        runtime.calendar.refresh()
        refreshCalendar(); refresh()
        shell.start()
    }
}
