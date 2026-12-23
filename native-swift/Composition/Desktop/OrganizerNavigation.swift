import AppKit
import AppShell
import PlannerUI

/// Diseño B: the range controls left the bar for the keyboard (as Calendario: ⌘T hoy, ⌘← ⌘→, ⌘1 ⌘2 ⌘3) and the
/// «Visualización» menu; a click on the date goes from the day to its week and back.
extension DesktopOrganizer {
    /// The navigation a key event asks for, if it is one (never while typing in a field).
    func navigation(for event: NSEvent) -> (() -> Void)? {
        guard event.type == .keyDown, event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
              !(screen.window?.firstResponder is NSTextView) else { return nil }
        let planner = screen.planner
        switch event.keyCode {
        case 123: return { planner.step(-1) }
        case 124: return { planner.step(1) }
        default: break
        }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "t": return { planner.goToToday() }
        case "1": return { planner.select(.day) }
        case "2": return { planner.select(.threeDays) }
        case "3": return { planner.select(.week) }
        default: return nil
        }
    }

    /// The date pressed: Día ↔ Semana.
    func toggleWeek() { screen.planner.select(screen.planner.state.mode == .week ? .day : .week) }

    /// «Visualización»: Ir a hoy, Anterior, Siguiente · Día, 3 días, Semana.
    func viewMenuItems() -> [NSMenuItem] {
        let planner = screen.planner
        func item(_ title: String, _ key: String, run: @escaping () -> Void) -> NSMenuItem {
            let item = OrganizerMenuItem(title, run: run)
            item.keyEquivalent = key; item.keyEquivalentModifierMask = .command
            return item
        }
        let left = String(Character(UnicodeScalar(UInt16(NSLeftArrowFunctionKey))!))
        let right = String(Character(UnicodeScalar(UInt16(NSRightArrowFunctionKey))!))
        return [
            item("Ir a hoy", "t") { planner.goToToday() },
            item("Anterior", left) { planner.step(-1) },
            item("Siguiente", right) { planner.step(1) },
            .separator(),
            item("Día", "1") { planner.select(.day) },
            item("3 días", "2") { planner.select(.threeDays) },
            item("Semana", "3") { planner.select(.week) },
        ]
    }
}
