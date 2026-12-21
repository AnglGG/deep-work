import AppKit
@testable import DesktopComposition
@testable import AppShell
import PowerAdapter

private final class FakeAssertion: PowerAssertionHolding {
    var held: [KeepAwakeAssertion?] = []
    func hold(_ kind: KeepAwakeAssertion?) -> Bool { held.append(kind); return true }
}
private final class FakeConditions: PowerConditionsSource {
    var now = PowerConditions(onCharger: true, batteryPercent: 80, thermal: .nominal)
    var started = 0, stopped = 0
    func start(_ onChange: @escaping (PowerConditions) -> Void) -> PowerConditions { started += 1; return now }
    func stop() { stopped += 1 }
}
private final class FakeLid: LidLocking {
    var asked: [Bool] = []
    func set(_ held: Bool, _ onState: @escaping (LidLockState) -> Void) { asked.append(held); onState(held ? .held : .released) }
}

/// «Mantener despierto» in the notch, through fakes: the cup's menu picks a mode on the controller, the cup fills, the
/// limit line shows (tapa cerrada on battery), and quitting releases everything. No IOKit, no socket.
@MainActor func organizerKeepAwakeChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    try check("Keep awake: the fixture starts", try fixture.start())
    let organizer = fixture.organizer
    let assertion = FakeAssertion(), conditions = FakeConditions(), lid = FakeLid()
    let keepAwake = OrganizerKeepAwake(controller: KeepAwakeController(assertion: assertion, conditions: conditions, lidLock: lid))
    let surface = SystemNotchSurface(preferences: NotchPreferencesStub(), screen: { nil }, present: { _ in },
                                     watchesScreenCapture: false) { _ in }
    let notch = OrganizerNotch(notch: surface, organizer: organizer, keepAwake: keepAwake)
    defer { notch.stop(); organizer.stop() }
    try check("Keep awake: the notch offers the cup, off, and nothing is held or observed",
        surface.view.events.keepAwakeMenu != nil && !surface.view.feed.keepAwake && assertion.held.isEmpty && conditions.started == 0)
    func menu() -> NSMenu { surface.view.events.keepAwakeMenu!() }
    func pick(_ title: String) {
        let item = menu().items.first { $0.title == title }!
        _ = (item.target as? NSObject)?.perform(item.action!, with: item)
    }
    try check("Keep awake: the menu lists the four modes with «Dormir con normalidad» checked",
        menu().items.map(\.title) == ["Dormir con normalidad", "Despierto", "Pantalla apagada", "Tapa cerrada"]
            && menu().items.first?.state == .on)
    pick("Despierto")
    try check("Keep awake: «Despierto» holds the display assertion and fills the cup",
        assertion.held.last == .preventDisplaySleep && surface.view.feed.keepAwake && menu().items[1].state == .on)
    conditions.now = PowerConditions(onCharger: false, batteryPercent: 80, thermal: .nominal)
    pick("Dormir con normalidad"); pick("Tapa cerrada")
    try check("Keep awake: «Tapa cerrada» on battery stays at pantalla apagada and says why, without the lid lock",
        menu().items.last?.title == "Tapa cerrada solo con cargador" && menu().items.last?.isEnabled == false && !lid.asked.contains(true))
    conditions.now = PowerConditions(onCharger: true, batteryPercent: 80, thermal: .nominal)
    pick("Dormir con normalidad"); pick("Tapa cerrada")
    try check("Keep awake: «Tapa cerrada» with the charger takes the lid lock", lid.asked.last == true && surface.view.feed.keepAwake)
    keepAwake.stop()
    try check("Keep awake: quitting releases the lid lock and the assertion and stops observing",
        lid.asked.last == false && assertion.held.last == .some(nil) && conditions.stopped >= 1)
}
