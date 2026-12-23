import SwiftUI
import PhoneCore

@main
struct DeepWorkApp: App {
    @UIApplicationDelegateAdaptor(Delegate.self) private var delegate
    @Environment(\.scenePhase) private var phase
    @State private var model: DayModel

    init() {
        #if DEBUG || MEDIR
        Place.applyArguments()
        #endif
        let model = DayModel(store: Place.store)
        _model = State(initialValue: model)
        Delegate.model = model
    }
    var body: some Scene {
        WindowGroup {
            RootView().environment(model).environment(\.locale, Place.calendar.locale!).preferredColorScheme(.dark).tint(.ink)
                .onOpenURL { if $0.host() == "apuntar" { model.openCapture() } }
                .onChange(of: phase, initial: true) { if phase == .active { model.wake() } }
        }
    }
}

final class Delegate: NSObject, UIApplicationDelegate {
    static var model: DayModel?
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        Notices.shared.begin()
        if Place.cloud != nil {
            application.registerForRemoteNotifications()
            Task { await Self.model?.subscribe() }
        }
        return true
    }
    /// The Mac published.
    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any], fetchCompletionHandler done: @escaping (UIBackgroundFetchResult) -> Void) {
        guard Connection.isSync(userInfo), let model = Self.model else { return done(.noData) }
        Task { await model.synced(); done(.newData) }
    }
}
