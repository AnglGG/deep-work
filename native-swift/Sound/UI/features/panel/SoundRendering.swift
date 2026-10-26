import AppKit

extension SoundPanel {
    func render(_ state: UISoundSnapshot) {
        for (index, button) in choices.enumerated() {
            button.state = UISoundKind.allCases[index] == state.sound ? .on : .off
        }
        let youtube = state.sound == .youtube, music = state.sound == .music
        let noisy = [.brown, .pink, .white].contains(state.sound)
        if noisy { noiseKind = state.sound }
        noise.state = noisy ? .on : .off
        for index in 0..<3 { choices[index].isHidden = !noisy }
        for view in [editorLabel, addToggle, scroll, shuffle] { view.isHidden = !youtube }
        editor.isHidden = !youtube || !adding; add.isHidden = editor.isHidden
        addToggle.title = adding ? "Cancelar" : "Añadir…"
        addToggle.setAccessibilityLabel(adding ? "Cerrar editor de enlaces y conservar borrador" : "Añadir enlaces de YouTube")
        addToggle.setAccessibilityExpanded(adding)
        let silent = state.sound == .silent
        for view in [keep, volume, volumeLabel, volumeValue] as [NSView] { view.isHidden = silent }
        for view in [current, playbackState] { view.isHidden = silent }
        for view in [tracks, credit, importButton] { view.isHidden = !music }
        credit.isHidden = !music || credit.stringValue.isEmpty
        previous.isHidden = (!youtube && !music) || (youtube && state.library.isEmpty); next.isHidden = previous.isHidden
        cancel.isHidden = !youtube || !state.playback.loading
        play.isHidden = state.sound == .silent
        footer.title = "♪ " +
            ([.music, .youtube, .silent].contains(state.sound) ? "Música" : state.sound.title)
        footer.setAccessibilityLabel(state.playback.playing ? "Pausar sonido" : "Reproducir sonido")
        volume.doubleValue = state.volume
        volumeValue.stringValue = "\(Int(state.volume.rounded()))%"
        keep.state = state.pauseSound ? .off : .on
        shuffle.state = state.shuffle ? .on : .off
        let single = state.library.first(where: { $0.url == state.youtubeURL })?.type == "video"
        shuffle.isHidden = !youtube || state.library.isEmpty
        let matches = state.playback.connected && !state.playback.sourceURL.isEmpty && state.playback.sourceURL == state.youtubeURL
        shuffle.isEnabled = !single && matches
        previous.isEnabled = youtube ? matches && !single : state.tracks.count > 1
        next.isEnabled = previous.isEnabled
        playbackState.usesSingleLineMode = false; playbackState.cell?.wraps = true; playbackState.cell?.isScrollable = false
        playbackState.maximumNumberOfLines = 2; playbackState.lineBreakMode = .byWordWrapping
        renderPlayback(state)
        feedback.stringValue = !youtube ? state.message : state.playback.loading ? "Comprobando… La selección actual continúa." :
            !state.playback.error.isEmpty && state.playback.errorCode == 0 ? state.playback.error : state.message
        if youtube && state.library.isEmpty && feedback.stringValue.isEmpty {
            feedback.stringValue = "Tu biblioteca empieza aquí. Pega una canción o una lista para guardarla."
        }
        retry.isHidden = !youtube || state.playback.error.isEmpty
        undo.isHidden = !state.canUndo || silent
        feedback.isHidden = silent
        let signature = state.tracks.map { $0.id + $0.title }.joined()
        if tracks.toolTip != signature {
            tracks.removeAllItems()
            for track in state.tracks { tracks.addItem(withTitle: track.title); tracks.lastItem?.representedObject = track.id }
            tracks.toolTip = signature
        }
        if let item = tracks.itemArray.first(where: { $0.representedObject as? String == state.trackID }) { tracks.select(item) }
        tracks.isEnabled = !state.tracks.isEmpty
        let track = state.tracks.first(where: { $0.id == state.trackID })
        credit.stringValue = track.map { [$0.artist, $0.license].filter { !$0.isEmpty }.joined(separator: " · ") } ??
            "Añade música para escucharla sin conexión."
        reconcileRows(state)
    }
    func reconcileRows(_ state: UISoundSnapshot) {
        let ids = Set(state.library.map(\.id))
        for id in Array(libraryRows.keys) where !ids.contains(id) { libraryRows.removeValue(forKey: id)?.removeFromSuperview() }
        for (index, item) in state.library.enumerated() {
            let row = libraryRows[item.id] ?? YouTubeRow(id: item.id, controller: controller)
            if libraryRows[item.id] == nil { libraryRows[item.id] = row; rows.addSubview(row) }
            let fallback = item.title == (item.type == "list" ? "Lista" : "Vídeo") + " · " + String(item.id.split(separator: ":").last ?? "")
            let title = fallback ? (item.type == "list" ? "Lista guardada" : "Vídeo guardado") + " \(index + 1)" : item.title
            let confirmed = item.url == state.playback.sourceURL && state.playback.connected
            row.update(title: title, subtitle: confirmed ? (state.playback.playing ? "Reproduciendo" : "En pausa") :
                item.url == state.youtubeURL ? "Seleccionado" : item.type == "list" ? "Lista" : "Vídeo", active: item.url == state.youtubeURL)
            row.link = item.url; row.toolTip = item.url; row.select.setAccessibilityHelp(item.url)
            row.actions.setAccessibilityLabel("Acciones de " + title)
            row.onEditingChange = { [weak self] in self?.synchronizeEditing() }
            row.onRemoved = { [weak self] in
                guard let self else { return }; self.window?.makeFirstResponder(self.addToggle)
            }
            row.tagIndex = index
        }
        synchronizeEditing()
    }
    func synchronizeEditing() {
        let editing = libraryRows.values.contains { !$0.edit.isHidden }
        for row in libraryRows.values {
            for button in [row.select, row.rename, row.remove, row.actions] { button.isEnabled = !editing }
        }
    }
}
