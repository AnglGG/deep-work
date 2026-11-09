import AppKit
import AppShell
import SoundDomain

extension DesktopApplication {
    func route(_ action: ShellAction) throws {
        // The single-screen organizer has no Música: sound intents are ignored there.
        if organizer != nil, action.isSound { return }
        switch action {
        case .sound: confirmSoundSession(); try sound.toggle()
        case .previous: try sound.move(-1)
        case .next: try sound.move(1)
        case .source(let id): if let kind = SoundKind(rawValue: id) { try sound.choose(kind) }
        case .track(let id): try sound.selectTrack(id)
        case .youtubeSource(let id):
            guard sound.snapshot.library.contains(where: { $0.id == id }) else { return }
            confirmSoundSession(); try sound.choose(.youtube); try sound.selectSource(id)
        case .musicLibrary:
            guard shell.view.modalContent() == nil else { shell.onShow(); return }
            shell.onShow(); shell.view.presentSound(); soundPanel.revealLibrary()
        case .volume(let value): try sound.setVolume(Double(value))
        case .undo:
            if shell.destination == .calendar { try runtime.calendar.undo(); calendar.render() }
            else { history.undoLastChange() }
        case .agenda: shell.navigate(.calendar)
        default: try systemAction(action)
        }
    }
    public func start() throws {
        try runtime.commands.recoverReview()
        do { try runtime.replay() } catch { runtime.onError(error) }
        runtime.calendar.refresh()
        refreshCalendar(); refresh()
        shell.start()
        if let organizer { Task { await organizer.start() } }
    }
}

private extension ShellAction {
    var isSound: Bool {
        switch self {
        case .sound, .previous, .next, .musicLibrary, .source, .track, .youtubeSource, .volume: true
        default: false
        }
    }
}
