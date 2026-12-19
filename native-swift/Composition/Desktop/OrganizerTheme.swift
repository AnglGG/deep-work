import AppKit
import AppShell
import MotionSystem

/// The theme button of the organizer (TemaTransicion): a click switches to the other theme and fixes it (it stops
/// following the system); a right click offers «Seguir al sistema» / «Claro» / «Oscuro». The choice is the shell's
/// persisted appearance; this file only decides the transition the screen plays.
extension DesktopOrganizer {
    func toggleTheme() { chooseTheme(screen.dark ? .light : .dark) }

    func chooseTheme(_ mode: ShellAppearance) {
        guard let shell else { return }
        let system = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let target = mode == .dark || mode == .system && system
        if target != screen.dark { screen.switchTheme(toDark: target) { shell.chooseAppearance(mode) } }
        else { shell.chooseAppearance(mode) }
    }

    /// The app's theme changed (button, menu or system): the screen and its icon follow; a system change crossfades.
    func appearanceChanged(_ dark: Bool) { screen.followSystemTheme(dark: dark) }

    func themeMenu() -> NSMenu {
        let menu = NSMenu(title: "Tema")
        let current = shell?.appearance ?? .system
        for (index, entry) in [(ShellAppearance.system, "Seguir al sistema"), (.light, "Claro"), (.dark, "Oscuro")].enumerated() {
            if index == 1 { menu.addItem(.separator()) }
            let item = OrganizerMenuItem(entry.1) {}
            item.onRun = { [weak self, weak menu, weak item] in
                self?.chooseTheme(entry.0)
                // The menu bar keeps this menu: its tick follows the choice.
                menu?.items.forEach { $0.state = $0 === item ? .on : .off }
            }
            item.state = current == entry.0 ? .on : .off
            menu.addItem(item)
        }
        return menu
    }
}

/// A menu item that runs a closure.
final class OrganizerMenuItem: NSMenuItem {
    var onRun: () -> Void
    init(_ title: String, run: @escaping () -> Void) {
        self.onRun = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { onRun() }
}
