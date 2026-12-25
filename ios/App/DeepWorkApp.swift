import SwiftUI
import PhoneCore

@main
struct DeepWorkApp: App {
    @UIApplicationDelegateAdaptor(Delegate.self) private var delegate
    @Environment(\.scenePhase) private var phase
    private let opening = Opening.shared

    init() {
        #if DEBUG || MEDIR
        Place.applyArguments()
        #endif
        #if DEBUG
        // What the control does, for the flows: they cannot press it in Control Centre, and opening an address starts the app again.
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in Task { _ = try? await OpenCaptureIntent().perform() } },
                                        "local.angel.deepwork.control" as CFString, nil, .deliverImmediately)
        #endif
        opening.open()
        Place.notices = { await Notices.shared.schedule() }
        Place.deliver = { Opening.shared.deliver() }
        Place.canListen = Dictation.allowed(ask:); Place.listenAndWrite = Dictation.shared.run
    }
    @ViewBuilder private var root: some View {
        #if DEBUG || MEDIR
        RootView().overlay(alignment: .center) { if NoticeWindow.on { NoticeWindow() } }
        #else
        RootView()
        #endif
    }
    var body: some Scene {
        WindowGroup {
            Group { if let model = opening.model { root.environment(model) } else { UnreadView(retry: opening.wake) } }
                .environment(\.locale, Place.calendar.locale!).preferredColorScheme(.dark).tint(.ink)
                .onOpenURL { if $0.host() == "apuntar" { opening.model?.openCapture() } else if $0 == JottedActivity.link { opening.model?.showJotted() } }
                // Locking goes to the back so fast that `phase` may never say «inactive», and from the back iOS lets nothing onto the lock screen.
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in opening.model?.leaving(.inactive) }
                .onChange(of: phase, initial: true) { opening.model?.leaving(phase); if phase == .active { opening.wake() } }
        }
    }
}

/// A moment more from iOS, for what is on its way out. Given back also when it runs out: iOS closes the app that does not.
@MainActor final class Moment {
    private var id = UIBackgroundTaskIdentifier.invalid
    init() { id = UIApplication.shared.beginBackgroundTask { [self] in over() } }
    func over() { if id != .invalid { UIApplication.shared.endBackgroundTask(id); id = .invalid } }
}
final class Delegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        Notices.shared.begin()
        Notices.shared.sync = { Opening.shared.deliver() }
        Notices.shared.say = { Opening.shared.model?.say($0, undo: nil) }
        Notices.shared.active = { UIApplication.shared.applicationState == .active }
        Notices.shared.open = { notice, join in
            if let model = Opening.shared.model {
                let day = Day(notice.start, model.calendar), same = day == model.day
                Telling.together { model.close(); model.tab = .day; model.day = day; model.scroll(to: notice.start, animated: same) }
            }
            // The call needs no agenda.
            if join, let call = notice.join { application.open(call) }
        }
        Notices.shared.list = { if let model = Opening.shared.model { Telling.together { model.close(); model.tab = .tasks } } }
        if Place.cloud != nil { application.registerForRemoteNotifications() }
        return true
    }
    /// The first unlock since the phone was switched on: a notice of the Mac may have opened the app before it.
    func applicationProtectedDataDidBecomeAvailable(_ application: UIApplication) { if Opening.shared.model == nil { Opening.shared.wake() } }
    /// The Mac published.
    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any], fetchCompletionHandler done: @escaping (UIBackgroundFetchResult) -> Void) {
        if Connection.isSync(userInfo) { Opening.shared.open() }
        guard Connection.isSync(userInfo), let model = Opening.shared.model else { return done(.noData) }
        Task { await model.synced(); done(.newData) }
    }
}
