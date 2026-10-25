import AppKit

extension SoundPanel {
    func render(_ state: UISoundSnapshot) {
        for (index, button) in choices.enumerated() {
            button.state = UISoundKind.allCases[index] == state.sound ? .on : .off
        }
        let youtube = state.sound == .youtube, music = state.sound == .music
        for view in [editor, editorLabel, add, scroll, shuffle] { view.isHidden = !youtube }
        for view in [tracks, credit, importButton] { view.isHidden = !music }
        previous.isHidden = (!youtube && !music) || (youtube && state.library.isEmpty); next.isHidden = previous.isHidden
        cancel.isHidden = !youtube || !state.playback.loading
        current.isHidden = (!youtube && !music) || (youtube && state.library.isEmpty)
        play.isHidden = current.isHidden
        play.title = state.playback.playing ? "Pausar" : "Reproducir"
        play.setAccessibilityLabel(state.playback.playing ? "Pausar sonido" : "Reproducir sonido")
        footer.title = "♪ " +
            ([.music, .youtube, .silent].contains(state.sound) ? "Música" : state.sound.title)
        footer.setAccessibilityLabel(state.playback.playing ? "Pausar sonido" : "Reproducir sonido")
        volume.doubleValue = state.volume; volume.isEnabled = state.sound != .silent
        keep.state = state.pauseSound ? .off : .on
        shuffle.state = state.shuffle ? .on : .off
        let single = state.library.first(where: { $0.url == state.youtubeURL })?.type == "video"
        shuffle.isHidden = !youtube || state.library.isEmpty
        shuffle.isEnabled = !single
        previous.isEnabled = youtube ? state.playback.connected && !single : state.tracks.count > 1
        next.isEnabled = previous.isEnabled
        current.lineBreakMode = .byTruncatingTail
        current.maximumNumberOfLines = 2
        current.font = .systemFont(ofSize: 11, weight: .medium)
        current.stringValue = !state.playback.title.isEmpty ? state.playback.title : music
            ? state.tracks.first(where: { $0.id == state.trackID })?.title ?? "Reproducción" : "Reproducción"
        feedback.stringValue = state.playback.loading ? "Comprobando… La selección actual continúa." :
            !state.playback.error.isEmpty && state.playback.errorCode == 0 ? state.playback.error : state.message
        if youtube && state.library.isEmpty && feedback.stringValue.isEmpty {
            feedback.stringValue = "Tu biblioteca empieza aquí. Pega una canción o una lista para guardarla."
        }
        retry.isHidden = !youtube || state.playback.error.isEmpty
        undo.isHidden = !state.canUndo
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
            row.update(title: item.title, subtitle: (item.type == "list" ? "Lista" : "Vídeo") +
                       (item.url == state.youtubeURL ? state.playback.playing ? " · Reproduciendo" : " · En pausa" : ""),
                       active: item.url == state.youtubeURL)
            row.onEditingChange = { [weak self] in self?.synchronizeEditing() }
            row.onRemoved = { [weak self] in
                guard let self else { return }; self.window?.makeFirstResponder(self.editor)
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
