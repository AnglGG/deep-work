import AppKit

extension SoundPanel {
    /// Source, library and playback flow independently; optional feedback reserves its own row.
    func layoutContent(width: CGFloat, libraryHeight: CGFloat) -> CGFloat {
        let state = controller.snapshot, inner = width - 28
        let youtube = state.sound == .youtube, music = state.sound == .music
        sourceLabel.frame = NSRect(x: 14, y: 12, width: inner, height: 16)
        let column = (inner - 8) / 3
        for (index, button) in choices.enumerated() {
            button.frame = NSRect(x: 12 + CGFloat(index % 3) * (column + 4), y: 30 + CGFloat(index / 3) * 26, width: column, height: 26)
        }
        var y: CGFloat = 88
        content.dividers = [84]
        if youtube {
            editorLabel.frame = NSRect(x: 14, y: y, width: inner, height: 18); y += 20
            editor.frame = NSRect(x: 14, y: y, width: inner - 76, height: 40)
            add.frame = NSRect(x: width - 80, y: y + 5, width: 66, height: 30); y += 44
            if !cancel.isHidden { cancel.frame = NSRect(x: 12, y: y, width: 140, height: 26); y += 30 }
            scroll.frame = NSRect(x: 14, y: y, width: inner, height: libraryHeight)
            rows.frame = NSRect(x: 0, y: 0, width: inner, height: CGFloat(libraryRows.count) * 54)
            for row in libraryRows.values { row.frame = NSRect(x: 0, y: CGFloat(row.tagIndex) * 54, width: inner, height: 54) }
            y += libraryHeight + (libraryHeight > 0 ? 10 : 0)
            if !feedback.stringValue.isEmpty {
                feedback.frame = NSRect(x: 14, y: y, width: inner, height: 30); y += 30
            }
        } else if music {
            tracks.frame = NSRect(x: 14, y: y, width: inner, height: 28); y += 32
            credit.frame = NSRect(x: 14, y: y, width: inner, height: 30); y += 34
            importButton.frame = NSRect(x: 12, y: y, width: 130, height: 28); y += 34

        }
        if !youtube && !feedback.stringValue.isEmpty {
            feedback.frame = NSRect(x: 14, y: y, width: inner, height: 30); y += 30
        }
        if !undo.isHidden { undo.frame = NSRect(x: 12, y: y, width: 90, height: 26) }
        if !retry.isHidden { retry.frame = NSRect(x: undo.isHidden ? 12 : 110, y: y, width: 150, height: 26) }
        if !undo.isHidden || !retry.isHidden { y += 30 }
        if (youtube && !state.library.isEmpty) || music {
            content.dividers.append(y); y += 12
            current.frame = NSRect(x: 14, y: y, width: inner - 90, height: 30)
            play.frame = NSRect(x: width - 100, y: y, width: 86, height: 30); y += 32
            previous.frame = NSRect(x: 12, y: y, width: 76, height: 28)
            next.frame = NSRect(x: 92, y: y, width: 76, height: 28)
            shuffle.frame = NSRect(x: width - 112, y: y + 2, width: 98, height: 24); y += 32
        }
        volume.frame = NSRect(x: 14, y: y, width: inner, height: 20); y += 28
        keep.frame = NSRect(x: 14, y: y, width: inner, height: 22)
        return y + 34
    }
}
