import AppKit
import UniformTypeIdentifiers

extension AppDelegate {
    func makeMenu() {
        let bar = NSMenu()
        let item = NSMenuItem()
        bar.addItem(item)
        let menu = NSMenu()
        item.submenu = menu
        menu.addItem(withTitle: "Acerca de Deep Work", action: #selector(about), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Mostrar Deep Work", action: #selector(showWindow), keyEquivalent: "0")
        menu.addItem(withTitle: "Pausar sesión", action: #selector(pauseFromMenu), keyEquivalent: "p")
        let notchItem = menu.addItem(
            withTitle: "Contador en el notch", action: #selector(toggleNotch), keyEquivalent: "")
        notchMenuItem = notchItem
        menu.addItem(.separator())
        menu.addItem(withTitle: "Exportar historial…", action: #selector(exportHistory), keyEquivalent: "e")
        menu.addItem(withTitle: "Créditos de la música…", action: #selector(musicCredits), keyEquivalent: "")
        menu.addItem(withTitle: "Abrir carpeta de datos", action: #selector(revealData), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Ocultar Deep Work", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        menu.addItem(
            withTitle: "Salir de Deep Work", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let editItem = NSMenuItem()
        bar.addItem(editItem)
        let edit = NSMenu(title: "Edición")
        editItem.submenu = edit
        for (title, action, key) in [
            ("Deshacer", "undoCalendarOrText:", "z"), ("Cortar", "cut:", "x"), ("Copiar", "copy:", "c"), ("Pegar", "paste:", "v"),
            ("Seleccionar todo", "selectAll:", "a"),
        ] {
            edit.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        NSApp.mainMenu = bar
    }
    @objc func undoCalendarOrText() { bridge.undoCalendarOrText() }

    func chooseMusicFiles() {
        guard options.filePanelsAllowed else { return }
        showWindow()
        let panel = NSOpenPanel()
        panel.title = "Añadir música para concentrarte"
        panel.prompt = "Añadir"
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.beginSheetModal(for: window) { [weak self] response in
            if response == .OK { self?.bridge.importMusic(panel.urls) }
        }
    }
    @objc func exportHistory() {
        bridge?.exportText { [weak self] text in
            guard let self else { return }
            self.showWindow()
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "deep-work-historial.json"
            panel.beginSheetModal(for: self.window) { response in
                if response == .OK, let url = panel.url {
                    do { try text.write(to: url, atomically: true, encoding: .utf8) } catch {
                        NSAlert(error: error).beginSheetModal(for: self.window)
                    }
                }
            }
        }
    }
    @objc func revealData() { NSWorkspace.shared.open(stateURL.deletingLastPathComponent()) }
    @objc func musicCredits() {
        showWindow()
        let url = Bundle.main.resourceURL?.appendingPathComponent("music/manifest.json")
        let tracks =
            url.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONSerialization.jsonObject(with: $0) }
            as? [[String: String]] ?? []
        let text = tracks.map { track in
            let license = track["license"] ?? ""
            let link =
                license == "CC BY 3.0"
                ? "https://creativecommons.org/licenses/by/3.0/" : "https://creativecommons.org/licenses/by/4.0/"
            return [track["title"] ?? "", track["artist"] ?? "", license + " · " + link, track["source"] ?? ""].joined(
                separator: "\n")
        }.joined(separator: "\n\n")
        let alert = NSAlert()
        alert.messageText = "Música incluida"
        alert.informativeText = text + "\n\nConvertida de Ogg a MP3 para reproducción local."
        alert.beginSheetModal(for: window)
    }
    @objc func about() {
        let alert = NSAlert()
        alert.messageText = "Deep Work"
        alert.informativeText =
            "Sesiones de trabajo profundo con sonido y registro local.\n⌘ ↵ para empezar, pausar o continuar.\n\nTus datos permanecen en este Mac."
        alert.runModal()
    }
}
