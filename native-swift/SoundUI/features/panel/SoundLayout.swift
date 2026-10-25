import AppKit

extension SoundPanel {
    func arrange() {
        let state = controller.snapshot
        let compact = bounds.height <= 560
        footer.isHidden = externallyHosted
        expand.isHidden = externallyHosted
        let width: CGFloat = min(250, bounds.width - 32)
        let youtube = state.sound == .youtube, music = state.sound == .music
        let loadingHeight: CGFloat = cancel.isHidden ? 0 : 30
        let retryHeight: CGFloat = (retry.isHidden ? 0 : 30) + loadingHeight
        let libraryHeight = min((compact ? CGFloat(100) : 156) - retryHeight, CGFloat(libraryRows.count) * 54)
        let height: CGFloat = youtube ? (state.library.isEmpty ? 264 + retryHeight : libraryHeight + 310 + retryHeight) : music ? 250 : 168
        content.frame = NSRect(x: bounds.midX + 56 - width, y: max(12, bounds.height - height - 86), width: width, height: height)
        content.isHidden = !isExpanded
        footer.frame = NSRect(x: bounds.midX - 56, y: bounds.height - (compact ? 67 : 73), width: 78, height: 34)
        expand.frame = NSRect(x: bounds.midX + 22, y: bounds.height - (compact ? 67 : 73), width: 34, height: 34)
        let inner = width - 24, column = (inner - 4) / 3
        for (index, button) in choices.enumerated() {
            button.frame = NSRect(x: 12 + CGFloat(index % 3) * (column + 2), y: 12 + CGFloat(index / 3) * 30, width: column, height: 30)
        }
        var y: CGFloat = 80
        if youtube {
            editorLabel.frame = NSRect(x: 12, y: y, width: inner, height: 16)
            y += 20
            editor.frame = NSRect(x: 12, y: y, width: inner - 64, height: 48)
            add.frame = NSRect(x: width - 72, y: y + 7, width: 60, height: 30)
            cancel.frame = NSRect(x: 10, y: y + 49, width: 130, height: 26)
            y += 58 + loadingHeight
            scroll.frame = NSRect(x: 12, y: y, width: inner, height: libraryHeight)
            rows.frame = NSRect(x: 0, y: 0, width: inner, height: CGFloat(libraryRows.count) * 54)
            for row in libraryRows.values {
                row.frame = NSRect(x: 0, y: CGFloat(row.tagIndex) * 54, width: rows.bounds.width, height: 54)
            }
            y += libraryHeight + 6
            feedback.frame = NSRect(x: 12, y: y, width: state.canUndo ? inner - 82 : inner, height: 30);
            undo.frame = NSRect(x: width - 92, y: y, width: 80, height: 26); y += 26
            current.frame = NSRect(x: 12, y: y, width: inner, height: 18); y += 20
        } else if music {
            tracks.frame = NSRect(x: 12, y: y, width: inner, height: 30); y += 34
            credit.frame = NSRect(x: 12, y: y, width: inner, height: 30); y += 30
        }
        previous.frame = NSRect(x: 10, y: y, width: 66, height: 28)
        next.frame = NSRect(x: 76, y: y, width: 70, height: 28)
        if music {
            previous.frame.size.width = 56
            next.frame = NSRect(x: 66, y: y, width: 62, height: 28)
        }
        shuffle.frame = NSRect(x: width - 96, y: y + 2, width: 86, height: 24)
        importButton.frame = NSRect(x: width - 120, y: y, width: 110, height: 28)
        if youtube || music { y += 30 }
        if !youtube { feedback.frame = NSRect(x: 12, y: y, width: inner, height: 30) }
        retry.frame = NSRect(x: 10, y: y + 2, width: 140, height: 26)
        if !youtube { undo.frame = NSRect(x: width - 92, y: y, width: 80, height: 26) }
        volume.frame = NSRect(x: 12, y: height - 57, width: inner, height: 20)
        keep.frame = NSRect(x: 12, y: height - 30, width: inner, height: 22)
    }
}
@MainActor final class SoundSurface: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let shadow = NSShadow(); shadow.shadowColor = NSColor.black.withAlphaComponent(0.18)
        shadow.shadowBlurRadius = 14; shadow.shadowOffset = NSSize(width: 0, height: -5); shadow.set()
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(white: 0.12, alpha: 1) : NSColor(white: 0.935, alpha: 1)
        }.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 14, yRadius: 14).fill()
    }
}
@MainActor class FlippedSoundView: NSView { override var isFlipped: Bool { true } }
