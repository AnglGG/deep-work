import AppKit

extension SoundPanel {
    func configure() {
        configureViewport()
        configureDisclosures()
        make(footer, title: "▷ Música", id: "sound-toggle", action: #selector(toggle))
        make(expand, title: "⌄", id: "sound-options", action: #selector(expandPanel))
        footer.removeFromSuperview(); expand.removeFromSuperview(); addSubview(footer); addSubview(expand)
        let titles = ["Marrón", "Rosa", "Blanco", "Música", "YouTube", "Silencio"]
        for (index, kind) in UISoundKind.allCases.enumerated() {
            let button = SoundButton(); button.identifier = NSUserInterfaceItemIdentifier(kind.rawValue)
            make(button, title: titles[index], id: "sound-" + kind.rawValue, action: #selector(choose(_:)))
            button.tag = index; choices.append(button)
            button.plain = true
            button.selectionRow = index < 3; button.selectionControl = true
            if index < 3 { button.alignment = .left }
            button.setAccessibilityRole(.radioButton)
            button.onArrow = { [weak self] code in self?.navigateSource(index: index, code: code) }
        }
        editor.placeholderString = "Pega enlaces de YouTube, uno por línea"
        editor.setAccessibilityLabel("Guardar canciones o listas")
        editor.identifier = .init("youtube-url"); editor.font = .systemFont(ofSize: 11)
        editor.pasteText = paste; editor.target = self; editor.action = #selector(addSources)
        content.addSubview(editor)
        editorLabel.font = .systemFont(ofSize: 13, weight: .semibold); content.addSubview(editorLabel)
        make(play, title: "Reproducir", id: "sound-play", action: #selector(toggle))
        add.dark = true; play.dark = true
        previous.plain = true; next.plain = true
        previous.symbol = "backward.fill"; next.symbol = "forward.fill"
        make(add, title: "Añadir", id: "youtube-save", action: #selector(addSources))
        make(cancel, title: "Cancelar carga", id: "youtube-cancel", action: #selector(cancelLoad))
        scroll.documentView = rows; scroll.hasVerticalScroller = true; scroll.drawsBackground = false
        scroll.identifier = .init("youtube-library"); scroll.setAccessibilityLabel("Biblioteca de YouTube")
        content.addSubview(scroll)
        for label in [feedback, current, credit, playbackState, volumeLabel, volumeValue] {
            label.font = .systemFont(ofSize: 12); label.textColor = .secondaryLabelColor
            content.addSubview(label)
        }
        volumeValue.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        volumeValue.alignment = .right
        keep.setAccessibilityLabel(keep.title)
        feedback.maximumNumberOfLines = 2; feedback.lineBreakMode = .byWordWrapping
        feedback.identifier = .init("sound-feedback")
        make(previous, title: "Anterior", id: "sound-previous", action: #selector(movePrevious))
        make(next, title: "Siguiente", id: "sound-next", action: #selector(moveNext))
        previous.toolTip = "Anterior"; next.toolTip = "Siguiente"
        make(retry, title: "Reintentar YouTube", id: "youtube-connect", action: #selector(connect))
        make(undo, title: "Deshacer", id: "sound-undo", action: #selector(undoRemove))
        make(importButton, title: "Añadir archivos…", id: "music-import", action: #selector(importMusic))
        for (control, id, action) in [(shuffle as NSControl, "youtube-shuffle", #selector(shuffleChanged)),
            (keep, "sound-keep", #selector(keepChanged)), (volume, "sound-volume", #selector(volumeChanged)),
            (tracks, "music-track", #selector(trackChanged))] {
            control.identifier = .init(id); control.target = self; control.action = action
            control.font = .systemFont(ofSize: 11); content.addSubview(control)
        }
        for control in [shuffle, keep, volume] { control.focusRingType = .none }
        volume.setAccessibilityLabel("Volumen")
        tracks.setAccessibilityLabel("Pista de música")
    }
    func make(_ button: NSButton, title: String, id: String, action: Selector) {
        button.title = title; button.identifier = .init(id); button.target = self; button.action = action
        button.focusRingType = .none
        button.font = .systemFont(ofSize: 12); button.bezelStyle = .rounded
        button.setAccessibilityLabel(title); content.addSubview(button)
    }
    @objc func choose(_ sender: NSButton) {
        let kind = UISoundKind.allCases[sender.tag]
        if [.brown, .pink, .white].contains(kind) { noiseKind = kind }
        perform { try controller.choose(kind) }
    }
    @objc func toggle() { perform { try controller.toggle() } }
    @objc func expandPanel() { isExpanded.toggle(); needsLayout = true }
    @objc func addSources() {
        perform {
            let count = controller.snapshot.library.count
            _ = try controller.add(editor.stringValue)
            if controller.snapshot.library.count > count { editor.stringValue = "" }
        }
        window?.makeFirstResponder(editor)
    }
    @objc func movePrevious() { perform { try controller.move(-1) } }
    @objc func moveNext() { perform { try controller.move(1) } }
    @objc func cancelLoad() { perform { try controller.cancelConnection() } }
    @objc func connect() { perform { try controller.connect() } }
    @objc func undoRemove() { perform { try controller.undoRemove() } }
    @objc func shuffleChanged() { perform { try controller.setShuffle(shuffle.state == .on) } }
    @objc func keepChanged() { perform { try controller.setPauseSound(keep.state != .on) } }
    @objc func volumeChanged() { perform { try controller.setVolume(volume.doubleValue) } }
    @objc func trackChanged() {
        guard let id = tracks.selectedItem?.representedObject as? String else { return }
        perform { try controller.selectTrack(id) }
    }
    @objc func importMusic() {
        importFiles { [weak self] urls in
            guard let self else { return }
            self.perform { _ = try self.controller.importFiles(urls) }
        }
    }
}
