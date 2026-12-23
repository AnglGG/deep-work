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
    }
    var body: some Scene {
        WindowGroup {
            Group { if let model = opening.model { RootView().environment(model) } else { UnreadView(retry: opening.wake) } }
                .environment(\.locale, Place.calendar.locale!).preferredColorScheme(.dark).tint(.ink)
                .onOpenURL { if $0.host() == "apuntar" { opening.model?.openCapture() } }
                .onChange(of: phase, initial: true) { if phase == .active { opening.wake() } }
        }
    }
}

final class Delegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        Notices.shared.begin()
        if Place.cloud != nil { application.registerForRemoteNotifications() }
        return true
    }
    /// The first unlock since the phone was switched on: a notice of the Mac may have opened the app before it.
    func applicationProtectedDataDidBecomeAvailable(_ application: UIApplication) { if Opening.shared.model == nil { Opening.shared.wake() } }
    /// The Mac published.
    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any], fetchCompletionHandler done: @escaping (UIBackgroundFetchResult) -> Void) {
        guard Connection.isSync(userInfo), let model = Opening.shared.model else { return done(.noData) }
        Task { await model.synced(); done(.newData) }
    }
}
