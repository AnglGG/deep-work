import AppKit

extension SoundPanel {
    func configureViewport() {
        viewport.documentView = content; viewport.drawsBackground = false
        viewport.identifier = .init("sound-panel-scroll")
        viewport.setAccessibilityLabel("Opciones de sonido")
        addSubview(viewport)
    }
    func configureDisclosures() {
        make(noise, title: "Ruido", id: "sound-noise", action: #selector(chooseNoise))
        make(addToggle, title: "Añadir…", id: "youtube-add-toggle", action: #selector(toggleAdding))
        make(options, title: "Opciones", id: "sound-settings", action: #selector(toggleOptions))
        noise.plain = true; addToggle.plain = true; options.plain = true
        sourceLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        playbackState.font = .systemFont(ofSize: 11)
        volumeLabel.font = .systemFont(ofSize: 11)
    }
    @objc func chooseNoise() { perform { try controller.choose(noiseKind) } }
    @objc func toggleAdding() {
        adding.toggle(); refresh()
        window?.makeFirstResponder(adding ? editor : addToggle)
    }
    @objc func toggleOptions() { optionsExpanded.toggle(); refresh() }
}
