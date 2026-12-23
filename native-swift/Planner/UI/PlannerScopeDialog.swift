import AppKit

/// BloqueGestos 6: «Mover «Reunión CutMax»» for a block that repeats, as the system's alert over the window. Each button is an
/// answer (Solo este, Este y los siguientes, Todos): one press, ↵ for the first. Cancelar or esc leaves the series as it was.
/// The same alert asks before a change its guests are told about (`note`): one question, also when it repeats.
final class PlannerScopeDialog {
    let heading: String, alert = NSAlert()
    var onChoose: (PlannerScope) -> Void = { _ in }, onCancel: () -> Void = {}
    private let scopes: [PlannerScope]
    /// The answers that send an email to somebody: never ↵, nor the click that was already on its way.
    private(set) var writing: [NSButton] = []
    init(verb: String, title: String, repeats: Bool = true, note: String? = nil, button: String = "", writes: Set<PlannerScope> = [], held: Set<PlannerScope> = []) {
        heading = "\(verb) «\(title)»"; scopes = repeats ? PlannerScope.allCases : [.this]
        alert.messageText = heading; alert.informativeText = [repeats ? "Es un bloque que se repite." : nil, note].compactMap { $0 }.joined(separator: " ")
        for scope in scopes {
            let answer = alert.addButton(withTitle: repeats ? scope.title : button)
            // Refused for now: seen, and not to be chosen.
            if held.contains(scope) { answer.isEnabled = false } else if writes.contains(scope) { answer.keyEquivalent = ""; writing.append(answer) }
        }
        alert.addButton(withTitle: "Cancelar").keyEquivalent = "\u{1b}"
    }
    func show(over window: NSWindow) {
        writing.forEach { $0.isEnabled = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval) { [writing] in writing.forEach { $0.isEnabled = true } }
        alert.beginSheetModal(for: window) { self.answer($0) }
    }
    func answer(_ response: NSApplication.ModalResponse) {
        let index = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        if scopes.indices.contains(index) { onChoose(scopes[index]) } else { onCancel() }
    }
}
