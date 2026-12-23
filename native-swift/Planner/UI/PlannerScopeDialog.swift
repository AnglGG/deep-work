import AppKit

/// BloqueGestos 6: «Mover «Reunión CutMax»» for a block that repeats, as the system's alert over the window. Each button is an
/// answer (Solo este, Este y los siguientes, Todos): one press, ↵ for the first. Cancelar or esc leaves the series as it was.
final class PlannerScopeDialog {
    let heading: String, alert = NSAlert()
    var onChoose: (PlannerScope) -> Void = { _ in }, onCancel: () -> Void = {}
    init(verb: String, title: String) {
        heading = "\(verb) «\(title)»"
        alert.messageText = heading; alert.informativeText = "Es un bloque que se repite."
        for scope in PlannerScope.allCases { alert.addButton(withTitle: scope.title) }
        alert.addButton(withTitle: "Cancelar").keyEquivalent = "\u{1b}"
    }
    func answer(_ response: NSApplication.ModalResponse) {
        let index = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        if PlannerScope.allCases.indices.contains(index) { onChoose(PlannerScope.allCases[index]) } else { onCancel() }
    }
}
