import AppKit

extension ShellNotchView {
    func buildControls() {
        for (key, symbol, label, action) in [
            ("toggle", "pause.fill", "Pausar", ShellAction.toggle),
            ("rest", "cup.and.saucer.fill", "Descanso", .rest),
            ("finish", "checkmark", "Terminar sesión", .finish)] {
            let button = NotchButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: label)!, target: nil, action: nil)
            button.caption = key == "finish" ? "Terminar" : label; button.prominent = key == "toggle"
            if key == "finish" { button.accent = .systemGreen }
            button.isBordered = false; button.contentTintColor = .white
            button.setAccessibilityLabel(label); button.toolTip = label
            let handler = NotchHandler { [weak self] in self?.action(action) }
            handlers.append(handler); button.target = handler; button.action = #selector(NotchHandler.clicked)
            buttons[key] = button; addSubview(button)
        }
        let snooze = NSButton(title: "Más tarde", target: nil, action: nil)
        snooze.isBordered = false; snooze.font = .systemFont(ofSize: 11, weight: .medium)
        snooze.contentTintColor = NSColor.white.withAlphaComponent(0.6)
        snooze.attributedTitle = NSAttributedString(string: "Más tarde", attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.white.withAlphaComponent(0.6)])
        let snoozeHandler = NotchHandler { [weak self] in self?.foldNotice() }
        handlers.append(snoozeHandler); snooze.target = snoozeHandler; snooze.action = #selector(NotchHandler.clicked)
        buttons["snooze"] = snooze; addSubview(snooze)
        // A notice whose answer is «Deshacer» («Bloque descartado») offers it as the notch's undo pill, as Tareas does.
        let undo = NotchButton.undo(label: "Deshacer", tip: "Deshacer")
        let undoHandler = NotchHandler { [weak self] in self?.foldNotice() }
        handlers.append(undoHandler); undo.target = undoHandler; undo.action = #selector(NotchHandler.clicked)
        undo.isHidden = true; buttons["noticeUndo"] = undo; addSubview(undo)
    }
    static let undoFold = "Deshacer"
    func layoutControls() {
        let open = state.shown && state.isOpen && (!state.tabsEnabled || state.shownTab == .block)
        let row = ["toggle", "rest", "finish"]
        if state.tabsEnabled { layoutBlockControls(open: open) } else {
            let rowLeft = (bounds.width - CGFloat(row.count * 74 - 2)) / 2
            for (index, key) in row.enumerated() {
                buttons[key]?.frame = NSRect(x: rowLeft + CGFloat(index * 74), y: blockTop + 81, width: 72, height: 50)
                buttons[key]?.isHidden = !open
            }
            buttons["more"]?.isHidden = true
        }
        // A break starts from a running session; while on it, «Seguir» ends it.
        buttons["rest"]?.isEnabled = state.presentation.phase == "running"
        buttons["rest"]?.setAccessibilityLabel("Descanso de \(ShellHost.restMinutes) minutos")
        buttons["rest"]?.toolTip = "Pausa \(ShellHost.restMinutes) min con cuenta atrás"
        buttons["toggle"]?.image = NSImage(systemSymbolName: state.presentation.phase == "running" ? "pause.fill" : "play.fill", accessibilityDescription: "Pausar o continuar")
        buttons["toggle"]?.setAccessibilityLabel(state.presentation.phase == "running" ? "Pausar" : state.tabsEnabled ? "Reanudar" : "Continuar")
        if !state.tabsEnabled { (buttons["toggle"] as? NotchButton)?.caption = state.presentation.phase == "running" ? "Pausar" : "Seguir" }
        let undoes = state.noticeFold == Self.undoFold
        if let snooze = buttons["snooze"] {
            snooze.frame = NSRect(x: bounds.width - ShellNotchState.nudgeWing + 8, y: (state.notchHeight - 22) / 2, width: ShellNotchState.nudgeWing - 22, height: 22)
            snooze.isHidden = !(state.shown && state.nudging) || undoes; updateSnoozeTitle(snooze)
        }
        if let undo = buttons["noticeUndo"] as? NotchButton {
            // Right-aligned in the right wing, 14 pt in as the notice is on the left, centred on the notch's height.
            let width = undo.pillWidth, height: CGFloat = 24
            undo.frame = NSRect(x: bounds.width - 14 - width, y: (state.notchHeight - height) / 2, width: width, height: height)
            undo.isHidden = !(state.shown && state.nudging && undoes)
            undo.toolTip = "Deshacer: " + (state.notice ?? "")
        }
        // The collapsed session's equalizer sits next to the artwork while something plays.
        let showsEqualizer = state.present && !state.isOpen && state.sessionActive && !state.nudging && collapsedArtwork != nil
        if showsEqualizer || equalizerBuilt {
            equalizer.frame = NSRect(x: 40, y: (state.notchHeight - 12) / 2, width: 12, height: 12)
            equalizer.isHidden = !showsEqualizer
            equalizer.color = feed.nowPlaying?.tint.map { $0.blended(withFraction: 0.35, of: .white) ?? $0 } ?? .white
            equalizer.animating = showsEqualizer && state.playing && !state.reduceMotion
        }
    }
    var equalizerBuilt: Bool { subviews.contains { $0 is NotchEqualizer } }
}
extension ShellNotchView {
    /// The right-wing button folds the host notice with its own answer («Más tarde», «Permitir aquí»).
    func updateSnoozeTitle(_ button: NSButton) {
        let title = state.noticeFold
        guard button.title != title else { return }
        button.attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.white.withAlphaComponent(0.6)])
        button.setAccessibilityLabel(title); button.toolTip = title
    }
}
final class NotchHandler: NSObject {
    let action: () -> Void
    init(_ action: @escaping () -> Void) { self.action = action }
    @objc func clicked() { action() }
}
