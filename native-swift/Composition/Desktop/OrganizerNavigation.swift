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
        case 123: return day { planner.step(-1) }
        case 124: return day { planner.step(1) }
        default: break
        }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "t": return day { planner.goToToday() }
        case "1": return day { planner.select(.day) }
        case "2": return day { planner.select(.threeDays) }
        case "3": return day { planner.select(.week) }
        case "4": return { [weak self] in self?.showBoard(true) }
        default: return nil
        }
    }

    /// What is asked of the calendar shows it, if the board was in its place.
    private func day(_ act: @escaping () -> Void) -> () -> Void { { [weak self] in self?.showBoard(false); act() } }

    /// The date pressed: Día ↔ Semana.
    func toggleWeek() { screen.planner.select(screen.planner.state.mode == .week ? .day : .week) }

    /// «Visualización»: Ir a hoy, Anterior, Siguiente · Día, 3 días, Semana, Tablero.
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
            item("Ir a hoy", "t", run: day { planner.goToToday() }),
            item("Anterior", left, run: day { planner.step(-1) }),
            item("Siguiente", right, run: day { planner.step(1) }),
            .separator(),
            item("Día", "1", run: day { planner.select(.day) }),
            item("3 días", "2", run: day { planner.select(.threeDays) }),
            item("Semana", "3", run: day { planner.select(.week) }),
            item("Tablero", "4") { [weak self] in self?.showBoard(true) },
        ]
    }
}
