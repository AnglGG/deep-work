import AppKit

extension ShellNotchView {
    func buildControls() {
        for (key, symbol, label, action) in [
            ("toggle", "pause.fill", "Pausar", ShellAction.toggle),
            ("rest", "cup.and.saucer.fill", "Descanso", .rest),
            ("finish", "checkmark", "Terminar sesión", .finish), ("sound", "speaker.wave.2.fill", "Sonido", .sound),
            ("previous", "backward.end.fill", "Pista anterior", .previous), ("next", "forward.end.fill", "Pista siguiente", .next)] {
            let button = (key == "previous" || key == "next") ? NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: label)!, target: nil, action: nil) : NotchButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: label)!, target: nil, action: nil)
            if let round = button as? NotchButton {
                round.caption = key == "finish" ? "Terminar" : label; round.prominent = key == "toggle"
                if key == "finish" { round.accent = .systemGreen }
            }
            button.isBordered = false; button.contentTintColor = .white
            button.setAccessibilityLabel(label); button.toolTip = label
            let handler = NotchHandler { [weak self] in self?.action(action) }
            handlers.append(handler); button.target = handler; button.action = #selector(NotchHandler.clicked)
            buttons[key] = button; addSubview(button)
        }
        let snooze = NSButton(title: "No es trabajo", target: nil, action: nil)
        snooze.isBordered = false; snooze.font = .systemFont(ofSize: 11, weight: .medium)
        snooze.contentTintColor = NSColor.white.withAlphaComponent(0.6)
        snooze.attributedTitle = NSAttributedString(string: "No es trabajo", attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.white.withAlphaComponent(0.6)])
        snooze.setAccessibilityLabel("No es trabajo: silenciar el aviso una hora"); snooze.toolTip = "Silenciar el aviso una hora"
        let snoozeHandler = NotchHandler { [weak self] in
            if self?.state.notice != nil { self?.foldNotice() } else { self?.snoozeNudge() }
        }
        handlers.append(snoozeHandler); snooze.target = snoozeHandler; snooze.action = #selector(NotchHandler.clicked)
        buttons["snooze"] = snooze; addSubview(snooze)
        volume.minValue = 0; volume.maxValue = 100; volume.target = self; volume.action = #selector(volumeChanged)
        volume.setAccessibilityLabel("Volumen del sonido"); addSubview(volume)
        source.target = self; source.action = #selector(sourceChanged); source.isBordered = false
        source.font = .systemFont(ofSize: 10); source.setAccessibilityLabel("Elegir sonido o música"); addSubview(source)
    }
    @objc func volumeChanged() { action(.volume(volume.integerValue)) }
    @objc func sourceChanged() {
        guard let value = source.selectedItem?.representedObject as? String else { return }
        if value == "library" { action(.musicLibrary) }
        else if value.hasPrefix("youtube:") { action(.youtubeSource(String(value.dropFirst(8)))) }
        else if value.hasPrefix("track:") { action(.track(String(value.dropFirst(6)))) }
        else { action(.source(value)) }
        source.select(source.itemArray.first { ($0.representedObject as? String) == sound.source })
    }
    func updateSoundControls(rebuildMenu: Bool = true) {
        if rebuildMenu {
        source.removeAllItems()
        for (id, title) in [("white", "Ruido blanco"), ("pink", "Ruido rosa"), ("brown", "Ruido marrón"),
            ("youtube", "YouTube · mi lista"), ("music", "Mi música local"), ("silent", "Silencio")] {
            source.addItem(withTitle: title); source.lastItem?.representedObject = id
            if id == sound.source { source.select(source.lastItem) }
        }
        for track in sound.tracks {
            source.addItem(withTitle: track.title); source.lastItem?.representedObject = "track:" + track.id
        }
        source.selectedItem?.title = sound.title
        if !sound.youtube.isEmpty { source.menu?.addItem(.separator()) }
        for item in sound.youtube {
            let entry = NSMenuItem(title: item.title, action: nil, keyEquivalent: "")
            entry.representedObject = "youtube:" + item.id; entry.toolTip = item.title
            entry.state = sound.source == "youtube" && sound.youtubeID == item.id ? .on : .off
            source.menu?.addItem(entry)
        }
        source.menu?.addItem(.separator())
        source.addItem(withTitle: "Cambiar o añadir música…"); source.lastItem?.representedObject = "library"
        }
        volume.integerValue = sound.volume; volume.isEnabled = sound.source != "silent"
        buttons["sound"]?.isEnabled = sound.source != "silent"
        (buttons["sound"] as? NotchButton)?.caption = sound.failed ? "Reintentar" : "Sonido"
        buttons["sound"]?.setAccessibilityLabel(sound.failed ? "Reintentar sonido" : "Sonido")
        buttons["sound"]?.needsDisplay = true
        buttons["sound"]?.toolTip = sound.failed ? "Reintentar" : sound.playing ? "Pausar sonido" : "Reproducir sonido"
        buttons["sound"]?.image = NSImage(systemSymbolName: sound.playing ? "speaker.wave.2.fill" : "speaker.slash.fill", accessibilityDescription: "Sonido")
    }
    func layoutControls() {
        let open = state.shown && state.isOpen
        let row = state.soundControls ? ["toggle", "rest", "finish", "sound"] : ["toggle", "rest", "finish"]
        let rowLeft = state.soundControls ? 108 : (bounds.width - CGFloat(row.count * 74 - 2)) / 2
        for (index, key) in row.enumerated() {
            buttons[key]?.frame = NSRect(x: rowLeft + CGFloat(index * 74), y: state.notchHeight + 51, width: 72, height: 50)
        }
        // A break starts from a running session; while on it, «Seguir» ends it.
        buttons["rest"]?.isEnabled = state.presentation.phase == "running"
        buttons["rest"]?.setAccessibilityLabel("Descanso de \(ShellHost.restMinutes) minutos")
        buttons["rest"]?.toolTip = "Pausa \(ShellHost.restMinutes) min con cuenta atrás"
        buttons["toggle"]?.image = NSImage(systemSymbolName: state.presentation.phase == "running" ? "pause.fill" : "play.fill", accessibilityDescription: "Pausar o continuar")
        buttons["toggle"]?.setAccessibilityLabel(state.presentation.phase == "running" ? "Pausar" : "Continuar")
        (buttons["toggle"] as? NotchButton)?.caption = state.presentation.phase == "running" ? "Pausar" : "Seguir"
        source.frame = NSRect(x: 26, y: state.notchHeight + 115, width: bounds.width - 240, height: 24)
        buttons["previous"]?.frame = NSRect(x: bounds.width - 208, y: state.notchHeight + 116, width: 28, height: 24)
        buttons["next"]?.frame = NSRect(x: bounds.width - 174, y: state.notchHeight + 116, width: 28, height: 24)
        volume.frame = NSRect(x: bounds.width - 112, y: state.notchHeight + 118, width: 80, height: 20)
        buttons["snooze"]?.frame = NSRect(x: bounds.width - ShellNotchState.nudgeWing + 8, y: (state.notchHeight - 22) / 2, width: ShellNotchState.nudgeWing - 22, height: 22)
        for (key, button) in buttons {
            if key == "snooze" { button.isHidden = !(state.shown && state.nudging); updateSnoozeTitle(button); continue }
            button.isHidden = !open || (["previous", "next"].contains(key) && !["music", "youtube"].contains(sound.source))
                || (!state.soundControls && ["sound", "previous", "next"].contains(key))
        }
        source.isHidden = !open || !state.soundControls; volume.isHidden = !open || !state.soundControls
    }
}
extension ShellNotchView {
    /// The right-wing button folds the host notice or silences the nudge.
    func updateSnoozeTitle(_ button: NSButton) {
        let title = state.notice == nil ? "No es trabajo" : state.noticeFold
        guard button.title != title else { return }
        button.attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.white.withAlphaComponent(0.6)])
        button.setAccessibilityLabel(state.notice == nil ? "No es trabajo: silenciar el aviso una hora" : title)
        button.toolTip = state.notice == nil ? "Silenciar el aviso una hora" : title
    }
}
final class NotchHandler: NSObject {
    let action: () -> Void
    init(_ action: @escaping () -> Void) { self.action = action }
    @objc func clicked() { action() }
}
