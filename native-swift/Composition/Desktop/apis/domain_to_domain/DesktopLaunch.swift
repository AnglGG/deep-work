import AppKit
import AppShell
import os

/// Shared launch lifecycle; verification injects a composed app and a hidden window.
@MainActor public final class DesktopLaunch: NSObject, NSApplicationDelegate {
    public let application: DesktopApplication
    public let window: ShellWindowController
    public var historyMailbox: LocalHistoryMailbox?
    /// Processes that live with the app (production only): started after the app, stopped when it quits.
    /// Before the window: what must not miss a key. After it: the rest.
    public var onReady: () -> Void = {}, onLaunch: () -> Void = {}
    public var onRemote: ([String: Any]) -> Void = { _ in }
    public var onTerminate: () -> Void = {}
    public init(application: DesktopApplication, presentationAllowed: Bool = false, defaults: UserDefaults? = nil) {
        self.application = application
        window = ShellWindowController(host: application.shell,
            frameAutosaveName: defaults == nil ? nil : "DeepWorkWindow", presentationAllowed: presentationAllowed)
        super.init()
        window.observeLifecycle()
    }
    public func applicationDidFinishLaunching(_ notification: Notification) {
        var marks = [("al empezar", Self.sinceBorn())]
        do { try application.start() } catch { application.shell.notify(error.localizedDescription) }
        do { try historyMailbox?.start() } catch { application.shell.notify("Control local de historial no disponible.") }
        marks.append(("con datos", Self.sinceBorn()))
        // The global keys first: pressed from here on they wait for the app; before, macOS gives them to nobody. And the menu bar, whole.
        onReady()
        NSApp.mainMenu = application.shell.makeMenu()
        marks.append(("con menú", Self.sinceBorn()))
        window.show(); window.window.displayIfNeeded(); CATransaction.flush()
        if window.window.isVisible { Self.note(marks) }
        // iCloud, the notch and the updates: nothing of them is in the window, and they made it wait.
        onLaunch()
    }
    /// What macOS opens to put Writing Tools in «Edición» as the menu bar is set, with the window waiting: 16 ms less of the
    /// main thread in the bench, that has it in memory already; from the disk nobody has measured it.
    /// Asked for as the process begins, another thread has it by then. Elsewhere in some macOS to come, it is as if nobody had asked.
    nonisolated static let writingTools = "/System/Library/PrivateFrameworks/WritingToolsUI.framework/WritingToolsUI"
    nonisolated public static func warmUp() { DispatchQueue.global(qos: .userInteractive).async { _ = dlopen(writingTools, RTLD_LAZY) } }
    /// Milliseconds since macOS created this process.
    private static func sinceBorn() -> Int {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride, name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&name, 4, &info, &size, nil, 0) == 0 else { return 0 }
        let born = info.kp_proc.p_un.__p_starttime
        return Int((Date().timeIntervalSince1970 - Double(born.tv_sec) - Double(born.tv_usec) / 1e6) * 1000)
    }
    /// In the system's log, only times: `log show --info --predicate 'category == "arranque"'`.
    private static func note(_ marks: [(String, Int)]) {
        let total = sinceBorn(), steps = marks.map { "\($0.0) \($0.1)" }.joined(separator: ", ")
        Logger(subsystem: "local.angel.deepwork", category: "arranque").notice("Ventana en pantalla a los \(total, privacy: .public) ms (\(steps, privacy: .public))")
    }
    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply { window.shouldTerminate() }
    public func application(_ application: NSApplication, didReceiveRemoteNotification userInfo: [String: Any]) { onRemote(userInfo) }
    public func applicationWillTerminate(_ notification: Notification) { onTerminate(); historyMailbox?.stop() }
    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        window.reopen(); return true
    }
}
