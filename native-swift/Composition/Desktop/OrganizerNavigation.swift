import AppKit
import AppShell
import PlannerUI

/// Diseño B: the range controls left the bar for the keyboard (as Calendario: ⌘T hoy, ⌘← ⌘→, ⌘1 ⌘2 ⌘3) and the
/// «Visualización» menu, which also holds the legend (progressive disclosure) and the appearance.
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

    /// Shows or hides the legend (hidden at launch: its meaning is in each mark's tooltip).
    func setLegend(_ shown: Bool) {
        screen.planner.showsLegend = shown
        // A toast on screen moves above the strip at once (it keeps clear of the legend's text).
        screen.layoutSubtreeIfNeeded(); shell?.view.needsLayout = true; shell?.view.layoutSubtreeIfNeeded()
    }

    /// «Visualización»: Ir a hoy, Anterior, Siguiente · Día, 3 días, Semana · Mostrar leyenda · Apariencia.
    func viewMenuItems() -> [NSMenuItem] {
        let planner = screen.planner
        func item(_ title: String, _ key: String, run: @escaping () -> Void) -> NSMenuItem {
            let item = OrganizerMenuItem(title, run: run)
            item.keyEquivalent = key; item.keyEquivalentModifierMask = .command
            return item
        }
        let left = String(Character(UnicodeScalar(UInt16(NSLeftArrowFunctionKey))!))
        let right = String(Character(UnicodeScalar(UInt16(NSRightArrowFunctionKey))!))
        var items: [NSMenuItem] = [
            item("Ir a hoy", "t") { planner.goToToday() },
            item("Anterior", left) { planner.step(-1) },
            item("Siguiente", right) { planner.step(1) },
            .separator(),
            item("Día", "1") { planner.select(.day) },
            item("3 días", "2") { planner.select(.threeDays) },
            item("Semana", "3") { planner.select(.week) },
            .separator(),
        ]
        let legend = OrganizerMenuItem("Mostrar leyenda") {}
        legend.state = planner.showsLegend ? .on : .off
        legend.onRun = { [weak self, weak legend] in
            guard let self else { return }
            setLegend(!screen.planner.showsLegend); legend?.state = screen.planner.showsLegend ? .on : .off
        }
        items.append(legend)
        let appearance = NSMenuItem(title: "Apariencia", action: nil, keyEquivalent: "")
        appearance.submenu = themeMenu()
        items.append(appearance)
        return items
    }
}
