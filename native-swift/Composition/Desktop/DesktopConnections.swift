import AppKit
import AppShell
import SoundDomain
import CalendarDomain
import CalendarUI
import Sessions
import SessionUI

extension DesktopApplication {
    func wireSession(_ session: SessionScreen) {
        session.extensionWarning = { [weak runtime] minutes in
            guard let calendar = runtime?.calendar else { return "" }
            calendar.refreshUpcoming()
            if calendar.upcoming.status == "error" { return "No se pudo comprobar el siguiente bloque." }
            guard let next = calendar.nextConflict(minutes: minutes) else { return "" }
            let format = DateFormatter(); format.dateFormat = "HH:mm"
            return "Coincide con «\(next.title)» a las " + (CalendarDates.parse(next.start).map(format.string) ?? "") + "."
        }
        session.onPreparedStartConflict = { [weak self] objective in
            guard let self, let event = runtime.calendar.preparedEvent,
                  let plan = try? runtime.calendar.prepareStart(event),
                  runtime.calendar.nextConflict(minutes: plan.minutes, excluding: event) != nil else { return false }
            shell.navigate(.calendar); calendar.requestStart(event, minutes: plan.minutes, objective: objective); return true
        }
        session.onPreparedObjective = { [weak runtime] in runtime?.calendar.preparedObjective($0) ?? $0 }
        session.onPreparedKindChange = { [weak runtime] kind in
            guard let calendar = runtime?.calendar, let event = calendar.preparedEvent else { return }
            try calendar.setKind(kind, event: event)
        }
        session.onPresentationChange = { [weak self] in
            // Notes are inline, not a full overlay: Music remains operable while editing.
            self?.shell.view.sessionOverlayPresented = false
            self?._calendar?.reservesCompletionBand = self?._session?.needsPresentationPulse ?? false
            self?.shell.sessionPresentationChanged()
        }
    }
    func wireCalendar(_ calendar: CalendarScreen) {
        calendar.onRefresh = { [weak runtime] in try runtime?.replay() }
        calendar.onStarted = { [weak self] in if self?.organizer == nil { self?.shell.navigate(.session) } }
    }
    func connect() {
        shell.view.modalContent = { [weak self] in self?._calendar?.isEditing == true ? self?._calendar : nil }
        if let session = _session { wireSession(session) }
        if let calendar = _calendar { wireCalendar(calendar) }
        runtime.onChange = { [weak self] in self?.refresh() }
        // One session command publishes its change to the calendar and to the screens: the planner renders once,
        // after all of it, instead of once per notice.
        let changed = runtime.commands.changed
        runtime.commands.changed = { [weak self] in
            if let organizer = self?.organizer { organizer.coalescingRenders(changed) } else { changed() }
        }
        runtime.onError = { [weak self] in self?._calendar?.reportError($0) }
        runtime.commands.sound = { [weak self] intent in
            // No Música in the single-screen organizer: sessions never start or stop sound there.
            guard let self, organizer == nil else { return }
            let active = runtime.sessions.snapshot().active
            sound.setSession(id: active?.id ?? "", running: active?.phase == "running", review: false)
            do { try sound.handle(intent) } catch { sound.report(error) }
        }
        sound.onChange = { [weak self] in self?.refreshSound() }
        shell.view.soundRequested = { [weak self] in self?.confirmSoundSession() }
        _soundPanel?.onDismiss = { [weak self] in self?.shell.view.closeSound() }
        shell.lifecycleSuspension = { [weak runtime] in try runtime?.commands.suspend() }
        shell.forceSoundPause = { [weak sound] in try sound?.forcePause() }
        shell.pollSound = { [weak self] in self?.sound.refresh() }
        shell.shortcutsProtected = { [weak self] in (self?._session?.protectsShortcuts ?? false) || (self?._calendar?.isEditing ?? false) }
        shell.onForeground = { [weak self] in self?.resumeForeground() }
        runtime.calendar.onChange = { [weak self] _ in self?.refreshCalendar() }
        refresh()
        if organizer == nil { refreshSound() }
        refreshCalendar()
    }
    public func refresh() {
        if let sessionContext = _sessionContext { sessionContext.refresh() }
        if let session = _session { session.refresh() }
        if let sessionContext = _sessionContext { sessionContext.synchronizeFocus() }
        if organizer == nil {
            let active = runtime.sessions.snapshot().active
            sound.setSession(id: active?.id ?? "", running: active?.phase == "running", review: false)
        }
        shell.refresh()
        if shell.destination == .history { _history?.refresh() }
        if shell.destination == .calendar { renderCalendar() }
        organizer?.sessionChanged()
    }
    func renderCalendar() {
        if let organizer {
            if let calendar = _calendar, calendar.isEditing { calendar.render() }
            organizer.render()
        } else {
            calendar.render()
        }
    }
    func confirmSoundSession() {
        let active = runtime.sessions.snapshot().active
        sound.setSession(id: active?.id ?? "", running: active?.phase == "running", review: false)
    }
    func refreshSound() {
        if let soundPanel = _soundPanel {
            soundPanel.reservesCompletionBand = _session?.needsPresentationPulse ?? false
            soundPanel.refresh()
        }
        let value = sound.snapshot
        shell.soundPresentation = ShellSoundPresentation(source: value.sound.rawValue,
            title: value.playback.title.isEmpty ? value.sound.title : value.playback.title,
            playing: value.playback.playing, failed: !value.playback.error.isEmpty, volume: Int(value.volume),
            tracks: value.tracks.map { ShellSoundChoice(id: $0.id, title: $0.title) },
            youtube: value.library.enumerated().map { index, item in
                let fallback = item.title == (item.type == "list" ? "Lista" : "Vídeo") + " · " + String(item.id.split(separator: ":").last ?? "")
                return ShellSoundChoice(id: item.id, title: fallback ? (item.type == "list" ? "Lista guardada" : "Vídeo guardado") + " \(index + 1)" : item.title)
            }, youtubeID: value.library.first { $0.url == value.youtubeURL }?.id ?? "")
        shell.audioNeedsPulse = value.playback.playing || value.playback.loading
    }
    func refreshCalendar() {
        if shell.destination == .calendar { renderCalendar() }
        guard let session = _session else { return }
        _sessionContext?.refresh()
        let controller = runtime.calendar
        if let event = controller.preparedEvent, !controller.isSessionActive {
            session.connectPreparation(preparation, commands: runtime.commands)
            // Preview is read-only; actual start always revalidates.
            session.showPreparation(try? controller.preparedSession(event))
        } else { session.connectPreparation(nil, commands: nil); session.showPreparation(nil) }
    }
}
