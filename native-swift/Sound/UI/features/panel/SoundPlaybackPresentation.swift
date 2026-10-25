import AppKit

extension SoundPanel {
    func renderPlayback(_ state: UISoundSnapshot) {
        let playback = state.playback
        let youtube = state.sound == .youtube
        let hasYouTube = youtube && !playback.sourceURL.isEmpty
        let confirmed = hasYouTube && playback.connected
        let local = state.tracks.first { $0.id == playback.trackID }
        current.lineBreakMode = .byWordWrapping; current.maximumNumberOfLines = 2
        current.usesSingleLineMode = false; current.cell?.wraps = true; current.cell?.isScrollable = false
        current.cell?.truncatesLastVisibleLine = true
        current.font = .systemFont(ofSize: 14, weight: .semibold)
        current.textColor = .labelColor
        if state.sound == .silent {
            current.stringValue = ""; playbackState.stringValue = ""
        } else if youtube {
            current.stringValue = hasYouTube ? (playback.title.isEmpty ? "YouTube" : playback.title) :
                local?.title ?? "Elige una canción o lista"
            playbackState.stringValue = hasYouTube ? (confirmed ? (playback.playing ? "Reproduciendo" : "En pausa") : "Sin conexión con YouTube") :
                local != nil ? "Último audio · En pausa · «Escuchar» abre YouTube" : "Nada suena todavía"
        } else {
            current.stringValue = state.sound == .music ? local?.title ?? "Elige una pista" : state.sound.title
            playbackState.stringValue = playback.playing ? "Reproduciendo" : "En pausa"
        }
        let startsSelection = youtube && (!confirmed || playback.sourceURL != state.youtubeURL) && !playback.playing
        play.title = playback.playing ? "Pausar" : startsSelection ? "Escuchar" : "Reproducir"
        play.setAccessibilityLabel(playback.playing ? "Pausar sonido" : startsSelection ? "Escuchar selección de YouTube" : "Reproducir sonido")
        if hasYouTube && playback.sourceURL != state.youtubeURL {
            playbackState.stringValue = (playback.playing ? "Suena otra lista" : "Otra lista en pausa") + " · «Escuchar» cambia a la elegida"
        }
        current.toolTip = current.stringValue
        current.setAccessibilityLabel(current.stringValue)
        playbackState.toolTip = playbackState.stringValue
    }
}
