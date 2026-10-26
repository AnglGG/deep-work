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
        window?.makeFirstResponder(adding ? editor : addToggle)
    }
}
