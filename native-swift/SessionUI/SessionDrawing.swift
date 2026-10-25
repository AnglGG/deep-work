import AppKit

extension SessionScreen {
    public override func draw(_ dirtyRect: NSRect) {
        SessionBackdrop.draw(bounds, dark: dark)
        let muted = SessionStyle.color(dark ? 0.667 : 0.38)
        let compact = bounds.height <= 580
        if chrome == .reference { drawReferenceChrome(muted: muted, compact: compact) }
        if contextFooter == nil { drawFormDecorations() }
        let saved = completionID.flatMap { id in reading.records().first { $0.id == id } }
        let notice = !note.isHidden && message == "Guardado" ? "" : message == "Guardado"
            ? "Guardado · " + completionDuration(saved?.elapsedMs ?? 0) : message
        let noticeY = bounds.height - 30
        let besideActions = completionID != nil && note.isHidden && message == "Guardado"
        SessionStyle.text(notice, in: NSRect(x: besideActions ? bounds.midX - 180 : 20,
            y: noticeY, width: besideActions ? 180 : bounds.width - 40, height: 24),
                          size: 11, color: muted, centered: true)
    }
    private func completionDuration(_ ms: Double) -> String {
        if ms < 1000 { return "menos de 1 s" }
        if ms < 60000 { return "\(Int((ms / 1000).rounded())) s" }
        let minutes = Int(ms / 60000)
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(minutes % 60) min"
    }
    func drawFormDecorations() {
        let muted = SessionStyle.color(dark ? 0.667 : 0.38)
        if reading.snapshot().active == nil, let mode = buttons["timer"] {
            SessionStyle.color(dark ? 0.14 : 0.97).setFill()
            NSBezierPath(roundedRect: NSRect(x: mode.frame.minX, y: mode.frame.minY,
                width: mode.frame.width * 2, height: mode.frame.height), xRadius: 18, yRadius: 18).fill()
            SessionStyle.color(dark ? 0.18 : 0.93).setStroke()
            NSBezierPath(roundedRect: NSRect(x: mode.frame.minX, y: mode.frame.minY,
                width: mode.frame.width * 2, height: mode.frame.height), xRadius: 18, yRadius: 18).stroke()
            if !dial.stopwatch, let first = buttons["25"], let second = buttons["50"], let third = buttons["90"] {
                for pair in [(first, second), (second, third)] {
                    SessionStyle.text("·", in: NSRect(x: pair.0.frame.maxX, y: first.frame.minY + 5,
                        width: pair.1.frame.minX - pair.0.frame.maxX, height: 18), size: 11, color: muted, centered: true)
                }
            }
        }
        if reading.snapshot().active == nil, let kind = buttons[preparedPreview?.kind ?? configuration.kind] {
            SessionStyle.color(dark ? 0.929 : 0.086).setStroke()
            let path = NSBezierPath()
            path.move(to: NSPoint(x: kind.frame.minX + 6, y: kind.frame.maxY - 7))
            path.line(to: NSPoint(x: kind.frame.maxX - 6, y: kind.frame.maxY - 7))
            path.stroke()
        }
    }

}
