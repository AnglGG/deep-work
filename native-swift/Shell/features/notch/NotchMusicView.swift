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
    static let artSide: CGFloat = 108
    var progressRect: NSRect { NSRect(x: 0, y: 118, width: bounds.width, height: 22) }
    /// The controls' row: under the progress when the track has a length, else right under the header.
    static func controlsTop(_ nowPlaying: ShellNowPlaying?) -> CGFloat { (nowPlaying?.duration ?? 0) > 0 ? 146 : 118 }
    /// Header (artwork 108), progress and the 52 pt play button; «Nada sonando» is two lines.
    static func height(_ nowPlaying: ShellNowPlaying?) -> CGFloat { nowPlaying == nil ? 42 : controlsTop(nowPlaying) + 52 }
    override var isFlipped: Bool { true }
    init(events: ShellNotchEvents) {
        self.events = events
        super.init(frame: NSRect(origin: .zero, size: ShellNotchView.contentSize))
        wantsLayer = true
        for (command, symbol, label) in [(ShellMediaCommand.previous, "backward.fill", "Anterior"), (.toggle, "play.fill", "Reproducir"), (.next, "forward.fill", "Siguiente")] {
            let button = command == .toggle ? NotchPlayButton() : NSButton()
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: command == .toggle ? 20 : 22, weight: .semibold))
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
        buttons[.toggle]?.frame = NSRect(x: center - 26, y: y, width: 52, height: 52)
        buttons[.previous]?.frame = NSRect(x: center - 26 - 30 - 40, y: y + 6, width: 40, height: 40)
        buttons[.next]?.frame = NSRect(x: center + 26 + 30, y: y + 6, width: 40, height: 40)
    }
    private func changed() {
        let playing = nowPlaying?.playing ?? false
        let toggle = buttons[.toggle]
        toggle?.image = NSImage(systemSymbolName: playing ? "pause.fill" : "play.fill", accessibilityDescription: playing ? "Pausar" : "Reproducir")?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 20, weight: .semibold))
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
        if dirtyRect.intersects(NSRect(x: 0, y: 0, width: bounds.width, height: 120)) { drawHeader(now) }
        if dirtyRect.intersects(progressRect) { drawProgress(now) }
    }
    private func drawHeader(_ now: ShellNowPlaying) {
        let side = Self.artSide, art = NSRect(x: 0, y: 4, width: side, height: side)
        let clip = NSBezierPath(roundedRect: art, xRadius: 14, yRadius: 14)
        if let artwork = now.artwork {
            NSGraphicsContext.saveGraphicsState(); clip.addClip()
            artwork.draw(in: art, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
            NSGraphicsContext.restoreGraphicsState()
        } else {
            NSColor.white.withAlphaComponent(0.08).setFill(); clip.fill()
            NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 34, weight: .regular).applying(.init(paletteColors: [NSColor.white.withAlphaComponent(0.5)])))?
                .draw(in: art.insetBy(dx: 34, dy: 32), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        let x = side + 16, width = bounds.width - x
        NotchText.draw(now.title, in: NSRect(x: x, y: 22, width: width, height: 25), size: 19, weight: .bold)
        NotchText.draw(now.artist, in: NSRect(x: x, y: 50, width: width, height: 20), size: 15, weight: .regular, alpha: 0.62)
        if !now.app.isEmpty {
            NSColor.white.withAlphaComponent(0.62).setFill()
            NSBezierPath(ovalIn: NSRect(x: x, y: 82, width: 8, height: 8)).fill()
            NotchText.draw(now.app, in: NSRect(x: x + 14, y: 77, width: width - 14, height: 17), size: 12.5, weight: .regular, alpha: 0.62)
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

/// The light round play button of the music tab.
final class NotchPlayButton: NSButton {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.withAlphaComponent(0.9).setFill(); NSBezierPath(ovalIn: bounds).fill()
        let symbol = image?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 20, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [NSColor(calibratedWhite: 0.12, alpha: 1)])))
        guard let symbol else { return }
        let size = symbol.size, rect = NSRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
        symbol.draw(in: rect, from: .zero, operation: .sourceOver, fraction: isHighlighted ? 0.6 : 1, respectFlipped: true, hints: nil)
    }
}
