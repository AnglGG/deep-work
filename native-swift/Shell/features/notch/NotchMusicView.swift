import AppKit

/// «Música»: what macOS reports as playing in any app, with anterior / play / siguiente.
/// Drawn in one pass; the only timer is the 1 Hz progress, alive while the tab shows and something plays.
final class NotchMusicView: NSView {
    var events: ShellNotchEvents
    var nowPlaying: ShellNowPlaying? { didSet { if oldValue != nowPlaying { changed() } } }
    /// The tab is on screen. Off, the progress timer stops.
    var active = false { didSet { if oldValue != active { updateTimer() } } }
    private var timer: Timer?
    var timerRunning: Bool { timer != nil }
    private var buttons: [ShellMediaCommand: NSButton] = [:]
    private var handlers: [NotchHandler] = []
    /// One row: a 40 pt artwork, title and «artist · app», the three controls on the right; the progress under it.
    static let artSide: CGFloat = 40, playSide: CGFloat = 40, controlSide: CGFloat = 28
    var progressRect: NSRect { NSRect(x: 0, y: 52, width: bounds.width, height: 14) }
    /// Header and, when the track has a length, the progress row; «Nada sonando» is two lines.
    static func height(_ nowPlaying: ShellNowPlaying?) -> CGFloat { nowPlaying == nil ? 42 : (nowPlaying?.duration ?? 0) > 0 ? 66 : artSide }
    override var isFlipped: Bool { true }
    init(events: ShellNotchEvents) {
        self.events = events
        super.init(frame: NSRect(origin: .zero, size: ShellNotchView.contentSize))
        wantsLayer = true
        for (command, symbol, label) in [(ShellMediaCommand.previous, "backward.end.fill", "Anterior"), (.toggle, "play.fill", "Reproducir"), (.next, "forward.end.fill", "Siguiente")] {
            let button = command == .toggle ? NotchPlayButton() : NSButton()
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: command == .toggle ? 16 : 14, weight: .semibold))
            button.isBordered = false; button.imagePosition = .imageOnly; button.contentTintColor = .white
            button.setAccessibilityLabel(label); button.toolTip = label
            let handler = NotchHandler { [weak self] in self?.events.media(command) }
            handlers.append(handler); button.target = handler; button.action = #selector(NotchHandler.clicked)
            buttons[command] = button; addSubview(button)
        }
        changed()
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    deinit { timer?.invalidate() }
    override func layout() {
        super.layout()
        let side = Self.controlSide, mid = Self.artSide / 2
        let next = NSRect(x: bounds.width - side, y: mid - side / 2, width: side, height: side)
        let play = NSRect(x: next.minX - 8 - Self.playSide, y: 0, width: Self.playSide, height: Self.playSide)
        buttons[.next]?.frame = next; buttons[.toggle]?.frame = play
        buttons[.previous]?.frame = NSRect(x: play.minX - 8 - side, y: mid - side / 2, width: side, height: side)
    }
    private func changed() {
        let playing = nowPlaying?.playing ?? false
        let toggle = buttons[.toggle]
        toggle?.image = NSImage(systemSymbolName: playing ? "pause.fill" : "play.fill", accessibilityDescription: playing ? "Pausar" : "Reproducir")?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 16, weight: .semibold))
        toggle?.setAccessibilityLabel(playing ? "Pausar" : "Reproducir"); toggle?.toolTip = playing ? "Pausar" : "Reproducir"
        for button in buttons.values { button.isHidden = nowPlaying == nil }
        updateTimer(); needsDisplay = true; needsLayout = true
    }
    private func updateTimer() {
        let needed = active && nowPlaying?.playing == true && nowPlaying?.duration != nil
        if !needed { timer?.invalidate(); timer = nil; return }
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.setNeedsDisplay(self.progressRect)
        }
        timer.tolerance = 0.25
        RunLoop.main.add(timer, forMode: .common); self.timer = timer
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let now = nowPlaying else {
            NotchText.draw("Nada sonando", in: NSRect(x: 0, y: 2, width: bounds.width, height: 22), size: 15, weight: .semibold, alignment: .center)
            NotchText.draw("Pon música en Spotify, Música o el navegador", in: NSRect(x: 0, y: 26, width: bounds.width, height: 18),
                size: 12, alpha: 0.5, alignment: .center)
            return
        }
        if dirtyRect.intersects(NSRect(x: 0, y: 0, width: bounds.width, height: Self.artSide)) { drawHeader(now) }
        if dirtyRect.intersects(progressRect) { drawProgress(now) }
    }
    private func drawHeader(_ now: ShellNowPlaying) {
        let side = Self.artSide, art = NSRect(x: 0, y: 0, width: side, height: side)
        let clip = NSBezierPath(roundedRect: art, xRadius: 8, yRadius: 8)
        if let artwork = now.artwork {
            NSGraphicsContext.saveGraphicsState(); clip.addClip()
            artwork.draw(in: art, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
            NSGraphicsContext.restoreGraphicsState()
        } else {
            NSColor.white.withAlphaComponent(0.1).setFill(); clip.fill()
            NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 14, weight: .regular).applying(.init(paletteColors: [NSColor.white.withAlphaComponent(0.6)])))?
                .draw(in: art.insetBy(dx: 13, dy: 12), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        let x = side + 12, room = (buttons[.previous]?.frame.minX ?? bounds.width) - 12 - x
        NotchText.draw(now.title, in: NSRect(x: x, y: 1, width: room, height: 20), size: 15, weight: .semibold)
        let detail = [now.artist, now.app].filter { !$0.isEmpty }.joined(separator: " · ")
        NotchText.draw(detail, in: NSRect(x: x, y: 22, width: room, height: 16), size: 12, weight: .regular, alpha: 0.6)
    }
    private func drawProgress(_ now: ShellNowPlaying) {
        guard let duration = now.duration, duration > 0 else { return }
        let elapsed = now.elapsed(at: Date()), row = progressRect
        NotchText.draw(Self.time(elapsed), in: NSRect(x: 0, y: row.minY, width: 32, height: 14), size: 11, weight: .regular, alpha: 0.6, monospaced: true)
        NotchText.draw("−" + Self.time(duration - elapsed), in: NSRect(x: row.maxX - 40, y: row.minY, width: 40, height: 14),
            size: 11, weight: .regular, alpha: 0.6, alignment: .right, monospaced: true)
        let track = NSRect(x: row.minX + 44, y: row.midY - 1.5, width: row.width - 44 - 52, height: 3)
        NSColor.white.withAlphaComponent(0.38).setFill(); NSBezierPath(roundedRect: track, xRadius: 1.5, yRadius: 1.5).fill()
        let played = track.width * CGFloat(min(1, elapsed / duration))
        if played > 0 {
            NSColor.white.setFill()
            NSBezierPath(roundedRect: NSRect(x: track.minX, y: track.minY, width: max(3, played), height: track.height), xRadius: 1.5, yRadius: 1.5).fill()
        }
    }
    static func time(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return total >= 3600 ? String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60) : String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// The round play button of the music tab: white with black ink, as Bloque's «Pausar».
final class NotchPlayButton: NSButton {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        Theme.white.withAlphaComponent(isHighlighted ? 0.7 : 0.92).setFill(); NSBezierPath(ovalIn: bounds).fill()
        let symbol = image?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.black])))
        guard let symbol else { return }
        let size = symbol.size, rect = NSRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
        symbol.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}
