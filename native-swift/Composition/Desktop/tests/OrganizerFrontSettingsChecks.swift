import AppKit
import CaptureAdapter
@testable import DesktopComposition

/// macOS in memory: it answers how each permission stands and notes every question and opening.
final class PermitsFake: FrontPermitting, @unchecked Sendable {
    var states: [String: FrontPermit] = ["helium": .askable, "mail": .closed, "finder": .refused, FrontSource.accessibility: .askable]
    var answer = FrontPermit.allowed, asked: [String] = [], opened: [String] = []
    /// Several rows ask at once, each off the main thread: without the lock a read was sometimes not counted.
    private let lock = NSLock(); private var counted = 0
    var reads: Int { lock.withLock { counted } }
    func sources() -> [FrontSource] {
        [FrontSource(id: "finder", name: "Finder"), FrontSource(id: "helium", name: "Helium"), FrontSource(id: "mail", name: "Mail"),
         FrontSource(id: FrontSource.accessibility, name: "Twilight y archivos de otras apps", detail: "macOS lo llama Accesibilidad. Lee la ventana de delante.")]
    }
    func state(of id: String) async -> FrontPermit { lock.withLock { counted += 1; return states[id]! } }
    func ask(for id: String) async { lock.withLock { asked.append(id); states[id] = answer } }
    @MainActor func openSettings(for id: String) { opened.append(id) }
}

@MainActor func organizerFrontSettingsChecks(_ organizer: DesktopOrganizer, _ permits: PermitsFake, _ check: (String, Bool) throws -> Void) throws {
    organizer.openCapture()
    let view = organizer.settingsView()
    func row(_ id: String) -> FrontPermitRow { view.frontRows.first { $0.source.id == id }! }
    func back() { let before = permits.reads; NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil); spin { permits.reads >= before + 4 }; RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    spin { view.frontRows.allSatisfy { $0.permit != nil } }
    try check("Ajustes: each app says how it stands", row("helium").button.title == "Permitir…" && !row("helium").button.isHidden && row("mail").button.isHidden && row("mail").state.stringValue == "Abre Mail y vuelve"
        && row("finder").button.title == "Abrir Ajustes del Sistema")
    back()
    try check("Nothing is asked without pressing: neither the capture, nor Ajustes, nor coming back", permits.asked.isEmpty && permits.opened.isEmpty && permits.reads >= 8)
    row("helium").button.performClick(nil)
    try check("«Permitir…» asks for that one alone and shows the answer", spin { row("helium").state.stringValue == "Permitido" && row("helium").button.isHidden } && permits.asked == ["helium"])
    row("finder").button.performClick(nil)
    try check("Refused before, it goes to System Settings instead of asking again", permits.opened == ["finder"] && permits.asked == ["helium"])
    permits.states["mail"] = .askable; permits.states["finder"] = .allowed; back()
    try check("Coming back shows what changed outside", !row("mail").button.isHidden && row("finder").state.stringValue == "Permitido")
    permits.answer = .refused; row("mail").button.performClick(nil)
    try check("A no is not asked again", spin { row("mail").button.title == "Abrir Ajustes del Sistema" && !row("mail").button.isHidden })
    permits.answer = .askable; row(FrontSource.accessibility).button.performClick(nil)
    try check("Accessibility, once asked, continues in System Settings", spin { row(FrontSource.accessibility).button.title == "Abrir Ajustes del Sistema" && !row(FrontSource.accessibility).button.isHidden })
}
