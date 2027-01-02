import Foundation
import PhoneCore
import WidgetKit

/// Where the app, the widgets and Siri meet: one file, one clock, one signal.
enum Place {
    static let group = "group.local.angel.deepwork"
    /// The iCloud container this app is signed for; nil in the simulator (`ios/device.sh` sets it).
    static let cloud = (Bundle.main.object(forInfoDictionaryKey: "DeepWorkCloudContainer") as? String).flatMap { $0.isEmpty ? nil : $0 }
    static let shared = UserDefaults(suiteName: group)
    static let shelf = JottedShelf(shared)
    static let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.locale = Locale(identifier: "es_ES"); c.timeZone = .autoupdatingCurrent; return c }()
    private static let file = (FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        ?? URL.applicationSupportDirectory.appendingPathComponent("Deep Work", isDirectory: true)).appendingPathComponent("agenda.json")
    static let store: AgendaStore = FileAgendaStore(url: file) {
        #if DEBUG || MEDIR
        return Agenda.sample(now: now, calendar)
        #else
        return Agenda()
        #endif
    }

    /// Debug builds can live at another hour («-ahora 2026-12-21T11:42:00»), to compare with the prototype.
    static var offset: TimeInterval {
        #if DEBUG || MEDIR
        return own ?? shared?.double(forKey: "offset") ?? 0
        #else
        return 0
        #endif
    }
    static var now: Date { Date().addingTimeInterval(offset) }
    static func now(_ real: Date) -> Date { real.addingTimeInterval(offset) }
    /// The system's timers count with the real clock.
    static func real(_ date: Date) -> Date { date.addingTimeInterval(-offset) }

    #if DEBUG || MEDIR
    /// Right after installing, what is written in the shared defaults is not read back at once.
    nonisolated(unsafe) private static var own: TimeInterval?
    static func applyArguments() {
        let arguments = UserDefaults.standard
        let format = DateFormatter(); format.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"; format.locale = Locale(identifier: "en_US_POSIX")
        own = arguments.string(forKey: "ahora").flatMap(format.date)?.timeIntervalSinceNow ?? 0; shared?.set(own!, forKey: "offset")
        if arguments.string(forKey: "datos") != nil { shared?.removeObject(forKey: "cumplesDeContactos"); shared?.removeObject(forKey: "ficha"); shared?.removeObject(forKey: "borrador"); shared?.removeObject(forKey: "apuntando"); shared?.removeObject(forKey: "dictando"); shared?.removeObject(forKey: "borrador-compartido"); shared?.set(arguments.bool(forKey: "control"), forKey: "apuntar"); chmod(file.path, 0o600); shared?.removeObject(forKey: "preguntado"); shared?.set(arguments.bool(forKey: "avisar"), forKey: "avisar") }
        // Without iCloud what is written waits to go out, for good: each opening read and wrote again the orders of every test before it.
        if ["ejemplo", "libres", "vacio", "nuevo", "planes"].contains(arguments.string(forKey: "datos")) { try? FileManager.default.removeItem(at: .applicationSupportDirectory.appendingPathComponent("Sync")) }
        switch arguments.string(forKey: "datos") {
        case "ejemplo": _ = try? store.update { $0 = .sample(now: now, calendar) }
        // The same, with what takes days: somebody's visit, and a trip that lacks three things.
        case "planes": _ = try? store.update {
            $0 = .sample(now: now, calendar); let today = Day(now, calendar)
            for (id, title) in [("p1", "Cómo ir"), ("p2", "Dónde dormimos"), ("p3", "Mirar dónde es la cena")] { $0.tasks.append(TaskEntry(id: id, title: title)) }
            $0.addPlan("Ana", today.adding(1, calendar), until: today.adding(3, calendar)); $0.addPlan("Oporto", today.adding(4, calendar), tasks: ["p1", "p2", "p3"])
        }
        // Nothing of his, and the shared boards with something.
        case "libres": _ = try? store.update { let free = Agenda.sample(now: now, calendar).free; $0 = Agenda(); $0.free = free }
        case "vacio": _ = try? store.update { $0 = Agenda() }
        case "nuevo": _ = try? store.update { $0 = Agenda(); $0.alone = true }
        case "ilegible": chmod(file.path, 0)
        // As a file that was locked and no longer is.
        case "ilegible-un-rato": chmod(file.path, 0); DispatchQueue.main.asyncAfter(deadline: .now() + 8) { chmod(file.path, 0o600) }
        default: break
        }
    }
    #endif

    /// The notices again, after a change made outside the app: these intents run in its process, that the system opens if it has to (`DeepWorkApp.init`).
    @MainActor static var notices: () async -> Void = {}
    /// And on its way to the Mac, with a moment more from iOS: without it, it stays on the phone until the app is opened. Nobody waits for it.
    @MainActor static var deliver: () -> Void = {}
    /// Listening is the app's too: the control only calls it. `true`: ask for the microphone if it was never asked.
    @MainActor static var canListen: (Bool) async -> Bool = { _ in false }
    @MainActor static var listenAndWrite: () async -> Void = {}

    // MARK: Signal between processes

    private static let signal = "local.angel.deepwork.agenda" as CFString
    /// Somebody changed the file: widgets, Live Activity and the open app follow.
    static func changed() {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(signal), nil, nil, true)
        WidgetCenter.shared.reloadAllTimelines()
    }
    static func listen(_ body: @escaping @MainActor () -> Void) {
        listener = body
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { Place.listener?() } }
        }, signal, nil, .deliverImmediately)
    }
    nonisolated(unsafe) private static var listener: (@MainActor () -> Void)?
}
