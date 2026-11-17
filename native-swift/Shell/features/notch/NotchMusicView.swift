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
    /// Compact, so the tab is about as tall as Bloque and Tareas: a 72 pt artwork beside three lines.
    static let artSide: CGFloat = 72, playSide: CGFloat = 40
    var progressRect: NSRect { NSRect(x: 0, y: 82, width: bounds.width, height: 22) }
    /// The controls' row: under the progress when the track has a length, else right under the header.
    static func controlsTop(_ nowPlaying: ShellNowPlaying?) -> CGFloat { (nowPlaying?.duration ?? 0) > 0 ? 108 : 80 }
    /// Header (artwork 72), progress and the 40 pt play button; «Nada sonando» is two lines.
    static func height(_ nowPlaying: ShellNowPlaying?) -> CGFloat { nowPlaying == nil ? 42 : controlsTop(nowPlaying) + playSide }
    override var isFlipped: Bool { true }
    init(events: ShellNotchEvents) {
        self.events = events
        super.init(frame: NSRect(origin: .zero, size: ShellNotchView.contentSize))
        wantsLayer = true
        for (command, symbol, label) in [(ShellMediaCommand.previous, "backward.fill", "Anterior"), (.toggle, "play.fill", "Reproducir"), (.next, "forward.fill", "Siguiente")] {
            let button = command == .toggle ? NotchPlayButton() : NSButton()
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: command == .toggle ? 16 : 17, weight: .semibold))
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
        let center = bounds.midX, y = Self.controlsTop(nowPlaying)
        let half = Self.playSide / 2
        buttons[.toggle]?.frame = NSRect(x: center - half, y: y, width: Self.playSide, height: Self.playSide)
        buttons[.previous]?.frame = NSRect(x: center - half - 20 - 34, y: y + 3, width: 34, height: 34)
        buttons[.next]?.frame = NSRect(x: center + half + 20, y: y + 3, width: 34, height: 34)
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
        if dirtyRect.intersects(NSRect(x: 0, y: 0, width: bounds.width, height: 80)) { drawHeader(now) }
        if dirtyRect.intersects(progressRect) { drawProgress(now) }
    }
    private func drawHeader(_ now: ShellNowPlaying) {
        let side = Self.artSide, art = NSRect(x: 0, y: 0, width: side, height: side)
        let clip = NSBezierPath(roundedRect: art, xRadius: 11, yRadius: 11)
        if let artwork = now.artwork {
            NSGraphicsContext.saveGraphicsState(); clip.addClip()
            artwork.draw(in: art, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
            NSGraphicsContext.restoreGraphicsState()
        } else {
            NSColor.white.withAlphaComponent(0.08).setFill(); clip.fill()
            NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 24, weight: .regular).applying(.init(paletteColors: [NSColor.white.withAlphaComponent(0.5)])))?
                .draw(in: art.insetBy(dx: 24, dy: 22), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        let x = side + 14, width = bounds.width - x
        NotchText.draw(now.title, in: NSRect(x: x, y: 6, width: width, height: 21), size: 16, weight: .bold)
        NotchText.draw(now.artist, in: NSRect(x: x, y: 29, width: width, height: 18), size: 13, weight: .regular, alpha: 0.62)
        if !now.app.isEmpty {
            NSColor.white.withAlphaComponent(0.62).setFill()
            NSBezierPath(ovalIn: NSRect(x: x, y: 55, width: 7, height: 7)).fill()
            NotchText.draw(now.app, in: NSRect(x: x + 13, y: 50, width: width - 13, height: 16), size: 12, weight: .regular, alpha: 0.62)
        }
    }
    private func drawProgress(_ now: ShellNowPlaying) {
        guard let duration = now.duration, duration > 0 else { return }
        let elapsed = now.elapsed(at: Date()), row = progressRect
        NotchText.draw(Self.time(elapsed), in: NSRect(x: 0, y: row.minY + 3, width: 44, height: 16), size: 12, alpha: 0.62, monospaced: true)
        NotchText.draw("-" + Self.time(duration - elapsed), in: NSRect(x: row.maxX - 50, y: row.minY + 3, width: 50, height: 16),
            size: 12, alpha: 0.62, alignment: .right, monospaced: true)
        let left = row.minX + 52, right = row.maxX - 58, mid = row.midY
        let split = left + (right - left) * CGFloat(min(1, elapsed / duration))
        // Played part: a gentle wave (as ILoveNotch); the rest: a flat, dimmer line.
        let wave = NSBezierPath(); wave.move(to: NSPoint(x: left, y: mid))
        var x = left
        while x < split { x = min(split, x + 2); wave.line(to: NSPoint(x: x, y: mid + sin((x - left) / 5) * 2.2)) }
        wave.lineWidth = 3; wave.lineCapStyle = .round; NSColor.white.setStroke(); wave.stroke()
        let rest = NSBezierPath(); rest.move(to: NSPoint(x: split + 4, y: mid)); rest.line(to: NSPoint(x: right, y: mid))
        rest.lineWidth = 3; rest.lineCapStyle = .round; NSColor.white.withAlphaComponent(0.25).setStroke()
        if split + 4 < right { rest.stroke() }
    }
    static func time(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return total >= 3600 ? String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60) : String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// The round play button of the music tab: the same muted fill as Bloque's «Pausar», never a white disc.
final class NotchPlayButton: NSButton {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        Theme.white.withAlphaComponent(isHighlighted ? 0.32 : 0.22).setFill(); NSBezierPath(ovalIn: bounds).fill()
        let symbol = image?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [Theme.white])))
        guard let symbol else { return }
        let size = symbol.size, rect = NSRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
        symbol.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}
