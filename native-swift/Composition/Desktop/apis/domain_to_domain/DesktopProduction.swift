import AppKit
import Sessions
import NativeApp
import CalendarAdapter
import AppShell
import SyncAdapter

/// The system clock plus the seconds since the last keyboard, mouse or trackpad event (no Accessibility needed).
struct IdleSessionClock: SessionIdleClock {
    var now: Double { Date().timeIntervalSince1970 * 1000 }
    var idleMs: Double { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) * 1000 }
}

public enum DesktopProduction {
    /// Factories are invoked only by the installed application entry, never by fixtures.
    @MainActor public static func launch(directory: URL, defaults: UserDefaults) throws -> DesktopLaunch {
        let clock = IdleSessionClock()
        // Google Calendar through its API when configured; EventKit otherwise.
        let googleClient = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/deep-work/google-oauth-client.json")
        let calendar = makeGoogleCalendarService(clientFile: googleClient, cacheDirectory: directory.appendingPathComponent("Calendar", isDirectory: true), open: { NSWorkspace.shared.open($0) }) ?? EventKitCalendarService()
        let runtime = try NativeRuntime(directory: directory, clock: clock, service: calendar)
        let preferences = ShellDefaultsPreferences(defaults: defaults)
        var notch: SystemNotchSurface?
        let factories = ShellAdapterFactories(pulse: { ShellTimerPulse() }, surfaces: { action in
            let surface = SystemNotchSurface(preferences: preferences, action: action)
            notch = surface
            return [SessionFeedbackSurface(completionFeedback: true), surface]
        })
        // Organizer: tasks (Todoist, Notion, Reminders) and ⌥Space.
        let organizer = OrganizerProduction(directory: directory)
        let application = try DesktopApplication(runtime: runtime, clock: clock, factories: factories, organizer: organizer.services)
        application.shell.notchEnabled = { preferences.notchEnabled }
        application.shell.toggleNotch = { notch?.setEnabled(!preferences.notchEnabled) }
        let launch = DesktopLaunch(application: application, presentationAllowed: true, defaults: defaults)
        let controlDirectory = directory.deletingLastPathComponent().appendingPathComponent("Deep Work Control", isDirectory: true)
        launch.historyMailbox = LocalHistoryMailbox(directory: controlDirectory, runtime: runtime)
        launch.historyMailbox?.notchDiagnostics = { notch?.diagnostics }
        launch.historyMailbox?.focusOrganizer = application.organizer
        application.organizer?.onSessionFinished = { T3CloseTrigger.run($0) }
        let actions = ShellSystemActions(host: application.shell, window: { [weak launch] in launch?.window.window },
            directory: directory, presentationAllowed: true)
        application.systemAction = { _ = try actions.handle($0) }
        // The notch's tabs (Bloque, Tareas): fed by the organizer.
        var notchTabs: OrganizerNotch?, noticeCenter: BlockNoticeCenter?
        launch.onReady = { [weak launch, weak application] in
            guard let window = launch?.window, let application else { return }
            organizer.start(application.organizer, showWindow: { [weak window] in window?.reopen() })
        }
        launch.onLaunch = { [weak application] in
            guard let application else { return }
            let owner: DesktopOrganizer = application.organizer
            let board = BlockNoticeCenter(), notices = OrganizerNotices(owner, board: board)
            noticeCenter = board; owner.notices = notices; board.begin(notices)
            // The iPhone, only in an app signed for the container (`scripts/build.sh` with its profile): without it iCloud answers nothing.
            if let container = Bundle.main.object(forInfoDictionaryKey: "DeepWorkCloudContainer") as? String {
                let cloud = CloudSyncTransport(container: container)
                do { try owner.startSync(["icloud": cloud]) } catch { application.shell.notify("No se puede sincronizar con el iPhone.") }
                NSApp.registerForRemoteNotifications()
                Task { try? await cloud.subscribe(as: "mac") }
            }
            if let notch {
                let keepAwake = OrganizerKeepAwake(store: .standard)
                notchTabs = OrganizerNotch(notch: notch, organizer: owner, keepAwake: keepAwake)
                keepAwake.restore()
            }
        }
        launch.onRemote = { [weak application] info in if CloudSyncTransport.isSync(info) { application?.organizer?.sync?.changed() } }
        launch.onTerminate = { noticeCenter?.notices?.close(); notchTabs?.keepAwake?.quit(); notchTabs?.stop(); organizer.stop() }
        return launch
    }
}
