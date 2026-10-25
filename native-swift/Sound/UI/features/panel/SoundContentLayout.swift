import AppKit

extension SoundPanel {
    /// Stacks only what the chosen source needs; Silence is the selector alone.
    func layoutContent(width: CGFloat, libraryHeight: CGFloat) -> CGFloat {
        let state = controller.snapshot, inner = width - 32
        let youtube = state.sound == .youtube, music = state.sound == .music, silent = state.sound == .silent
        let column = inner / 4
        for (index, button) in [noise, choices[3], choices[4], choices[5]].enumerated() {
            button.frame = NSRect(x: 14 + CGFloat(index) * column, y: 12, width: column, height: 30)
        }
        content.dividers = []
        if silent {
            let end = layoutFeedback(y: 48, width: width)
            return end == 48 ? 54 : end + 8
        }
        var y: CGFloat = 52
        if !noise.isHidden && noise.state == .on {
            for index in 0..<3 {
                choices[index].frame = NSRect(x: 16 + CGFloat(index) * inner / 3, y: y, width: inner / 3, height: 28)
            }
            y += 36
        }
        if youtube {
            current.frame = NSRect(x: 16, y: y, width: inner - 100, height: 40)
            play.frame = NSRect(x: width - 104, y: y + 4, width: 90, height: 32)
            playbackState.frame = NSRect(x: 16, y: y + 42, width: inner, height: 16); y += 62
        } else if music {
            tracks.frame = NSRect(x: 16, y: y, width: inner - 100, height: 28)
            play.frame = NSRect(x: width - 104, y: y - 2, width: 90, height: 32); y += 38
        } else {
            play.frame = NSRect(x: 16, y: y, width: 90, height: 32); y += 38
        }
        if (!state.library.isEmpty && youtube) || music {
            previous.frame = NSRect(x: 12, y: y, width: 40, height: 28)
            next.frame = NSRect(x: 52, y: y, width: 40, height: 28)
            shuffle.frame = NSRect(x: width - 116, y: y + 2, width: 100, height: 24)
            y += 34
        }
        volumeLabel.frame = NSRect(x: 16, y: y + 4, width: 58, height: 16)
        volume.frame = NSRect(x: 78, y: y, width: inner - 62, height: 24); y += 30
        keep.frame = NSRect(x: 16, y: y, width: inner, height: 26); y += 30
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
