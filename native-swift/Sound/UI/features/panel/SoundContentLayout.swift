import AppKit

extension SoundPanel {
    /// Stacks only what the chosen source needs; Silence is the selector alone.
    func layoutContent(width: CGFloat, libraryHeight: CGFloat) -> CGFloat {
        let state = controller.snapshot, inner = width - 32
        let youtube = state.sound == .youtube, music = state.sound == .music, silent = state.sound == .silent
        let column = inner / 4
        for (index, button) in [noise, choices[3], choices[4], choices[5]].enumerated() {
            button.frame = NSRect(x: 16 + CGFloat(index) * column, y: 12, width: column, height: 30)
        }
        content.sourceTrack = NSRect(x: 16, y: 12, width: inner, height: 30)
        content.dividers = []
        if silent { return 54 }
        var y: CGFloat = 54
        if noise.state == .on {
            for index in 0..<3 {
                choices[index].frame = NSRect(x: 16, y: y, width: inner, height: 28)
                y += 28
            }
            y += 12
        }
        current.frame = NSRect(x: 16, y: y, width: inner - 104, height: 38)
        playbackState.frame = NSRect(x: 16, y: y + 40, width: inner - 104, height: 30)
        play.frame = NSRect(x: width - 108, y: y + 4, width: 92, height: 32)
        y += 78
        if music {
            tracks.frame = NSRect(x: 16, y: y, width: inner, height: 28); y += 34
        }
        if (!state.library.isEmpty && youtube) || music {
            previous.frame = NSRect(x: 12, y: y, width: 40, height: 28)
            next.frame = NSRect(x: 52, y: y, width: 40, height: 28)
            shuffle.frame = NSRect(x: width - 116, y: y + 2, width: 100, height: 24)
            y += 34
        }
        volumeLabel.frame = NSRect(x: 16, y: y, width: inner - 50, height: 18)
        volumeValue.frame = NSRect(x: width - 66, y: y, width: 50, height: 18); y += 22
        volume.frame = NSRect(x: 16, y: y, width: inner, height: 24); y += 32
        keep.frame = NSRect(x: 16, y: y, width: inner, height: 40); y += 48
        if youtube {
            content.dividers = [y + 2]; y += 14
            editorLabel.frame = NSRect(x: 16, y: y + 5, width: inner - 90, height: 18)
            addToggle.frame = NSRect(x: width - 100, y: y, width: 86, height: 28); y += 30
            if adding {
                editor.frame = NSRect(x: 16, y: y, width: inner - 76, height: 42)
                add.frame = NSRect(x: width - 86, y: y + 6, width: 70, height: 30); y += 50
            }
            y = layoutFeedback(y: y, width: width)
            scroll.frame = NSRect(x: 16, y: y, width: inner, height: libraryHeight)
            rows.frame = NSRect(x: 0, y: 0, width: inner, height: CGFloat(libraryRows.count) * 64)
            for row in libraryRows.values { row.frame = NSRect(x: 0, y: CGFloat(row.tagIndex) * 64, width: inner, height: 64) }
            y += libraryHeight
        } else if music {
            content.dividers = [y + 2]; y += 14
            importButton.frame = NSRect(x: 14, y: y, width: 142, height: 28); y += 32
            if !credit.stringValue.isEmpty { credit.frame = NSRect(x: 16, y: y, width: inner, height: 30); y += 34 }
        }
        if !youtube { y = layoutFeedback(y: y, width: width) }
        return y + 10
    }
    private func layoutFeedback(y start: CGFloat, width: CGFloat) -> CGFloat {
        var y = start
        let inner = width - 32
        if !feedback.stringValue.isEmpty {
            feedback.frame = NSRect(x: 16, y: y, width: inner, height: 32); y += 34
        }
        var x: CGFloat = 14
        for (button, width) in [(undo, CGFloat(86)), (retry, 154), (cancel, 140)] where !button.isHidden {
            if x + width > inner + 16 { y += 32; x = 14 }
            button.frame = NSRect(x: x, y: y, width: width, height: 28)
            x += width + 8
        }
        if x > 14 { y += 32 }
        return y
    }
}
