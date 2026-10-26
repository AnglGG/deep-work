import AppKit

extension SoundPanel {
    func configureViewport() {
        viewport.documentView = content; viewport.drawsBackground = false
        viewport.identifier = .init("sound-panel-scroll")
        viewport.setAccessibilityLabel("Sonido")
        addSubview(viewport); addSubview(pointer)
    }
    func configureDisclosures() {
        make(noise, title: "Ruido", id: "sound-noise", action: #selector(chooseNoise))
        make(addToggle, title: "Añadir…", id: "youtube-add-toggle", action: #selector(toggleAdding))
        noise.selectionControl = true
        noise.setAccessibilityRole(.radioButton)
        noise.onArrow = { [weak self] code in self?.navigateSource(index: nil, code: code) }
        noise.plain = true; addToggle.plain = true
    }
    @objc func chooseNoise() { perform { try controller.choose(noiseKind) } }
    @objc func toggleAdding() {
        adding.toggle(); refresh()
        revealLibrary()
        window?.makeFirstResponder(adding ? editor : addToggle)
    }
    public func revealLibrary() {
        guard controller.snapshot.sound == .youtube else { return }
        layoutSubtreeIfNeeded()
        content.scrollToVisible(adding ? editor.frame.union(add.frame) : editorLabel.frame.union(addToggle.frame).union(scroll.frame))
        window?.makeFirstResponder(adding ? editor : addToggle)
    }
    func revealAddedSource(_ id: String) {
        layoutSubtreeIfNeeded()
        if let row = libraryRows[id] {
            window?.makeFirstResponder(row.select)
            rows.scrollToVisible(row.frame)
        }
        content.scrollToVisible(scroll.frame)
    }
    @objc func addSources() {
        perform {
            let count = controller.snapshot.library.count
            _ = try controller.add(editor.stringValue)
            if controller.snapshot.library.count > count, let added = controller.snapshot.library.last {
                editor.stringValue = ""; adding = false; refresh(); revealAddedSource(added.id)
            } else { window?.makeFirstResponder(editor) }
        }
    }
}
