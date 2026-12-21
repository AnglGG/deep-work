import AppKit
import Sessions
import Infrastructure
import NativeApp
import SoundAdapter
import CalendarAdapter
import AppShell

/// The system clock plus the seconds since the last keyboard, mouse or trackpad event (no Accessibility needed).
struct IdleSessionClock: SessionIdleClock {
    var now: Double { Date().timeIntervalSince1970 * 1000 }
    var idleMs: Double { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) * 1000 }
}

public enum DesktopProduction {
    /// Factories are invoked only by the installed application entry, never by fixtures.
    @MainActor public static func launch(directory: URL, resources: URL, defaults: UserDefaults) throws -> DesktopLaunch {
        let clock = IdleSessionClock()
        // Google Calendar through its API when configured; EventKit otherwise.
        let googleClient = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/deep-work/google-oauth-client.json")
        let calendar = makeGoogleCalendarService(clientFile: googleClient, cacheDirectory: directory.appendingPathComponent("Calendar", isDirectory: true), open: { NSWorkspace.shared.open($0) }) ?? EventKitCalendarService()
        let runtime = try NativeRuntime(directory: directory, clock: clock, service: calendar)
        let engine = try NativeSoundEngine(directory: directory,
            bundledDirectory: resources.appendingPathComponent("music"), youtube: IFramePlayback(), deferBundledScan: true)
        let preferences = ShellDefaultsPreferences(defaults: defaults)
        var notch: SystemNotchSurface?
        let factories = ShellAdapterFactories(pulse: { ShellTimerPulse() }, surfaces: { action in
            let surface = SystemNotchSurface(preferences: preferences, action: action)
            notch = surface
            return [SessionFeedbackSurface(completionFeedback: true), surface]
        })
        let picker = SoundFilePicker()
        let export = DesktopExportDestination()
        // Organizer: tasks (Todoist/Notion), Mac and iPhone usage and ⌥Space.
        let organizer = OrganizerProduction(directory: directory)
        let application = try DesktopApplication(runtime: runtime, clock: clock, engine: engine,
            factories: factories, exportDestination: export, importFiles: { picker.choose(completion: $0) },
            organizer: organizer.services)
        application.shell.notchEnabled = { preferences.notchEnabled }
        application.shell.toggleNotch = { notch?.setEnabled(!preferences.notchEnabled) }
        let launch = DesktopLaunch(application: application, presentationAllowed: true, defaults: defaults)
        let controlDirectory = directory.deletingLastPathComponent().appendingPathComponent("Deep Work Control", isDirectory: true)
        launch.historyMailbox = LocalHistoryMailbox(directory: controlDirectory, runtime: runtime)
        launch.historyMailbox?.notchDiagnostics = { notch?.diagnostics }
        launch.historyMailbox?.focusOrganizer = application.organizer
        application.organizer?.onSessionFinished = { T3CloseTrigger.run($0) }
        export.window = launch.window.window
        export.failed = { [weak application] in application?.shell.notify($0.localizedDescription) }
        let actions = ShellSystemActions(host: application.shell, window: { [weak launch] in launch?.window.window },
            directory: directory, presentationAllowed: true,
            exportHistory: { try runtime.document.sessions().exportSessionRecords(runtime.sessions.records()) },
            musicCredits: { engine.tracks.map { [$0.title, $0.artist, $0.license].joined(separator: " · ") }.joined(separator: "\n") })
        application.systemAction = { _ = try actions.handle($0) }
        // The notch's tabs (Bloque, Tareas): fed by the organizer.
        var notchTabs: OrganizerNotch?
        launch.onLaunch = { [weak launch, weak application] in
            guard let window = launch?.window, let owner = application?.organizer else { return }
            organizer.start(owner, showWindow: { [weak window] in window?.reopen() })
            if let notch {
                let keepAwake = OrganizerKeepAwake(store: .standard)
                notchTabs = OrganizerNotch(notch: notch, organizer: owner, keepAwake: keepAwake)
                keepAwake.restore()
            }
        }
        launch.onTerminate = { notchTabs?.keepAwake?.quit(); notchTabs?.stop(); organizer.stop() }
        return launch
    }
}
