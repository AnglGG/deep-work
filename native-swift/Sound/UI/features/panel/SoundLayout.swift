import AppKit

extension SoundPanel {
    /// The panel grows upward from its trigger: the surface bottom stays fixed and only the top moves.
    func arrange() {
        let atLibraryEnd = rows.bounds.height > 0 && scroll.contentView.bounds.maxY >= rows.bounds.maxY - 1
        let compact = bounds.height <= 560
        footer.isHidden = externallyHosted; expand.isHidden = externallyHosted
        let width = min(CGFloat(352), bounds.width - 40)
        let bottom: CGFloat = externallyHosted ? (compact ? 47 : 52) + (reservesCompletionBand ? 32 : 0) : 86
        let top: CGFloat = externallyHosted ? (compact ? 44 : 60) : 12
        let available = bounds.height - bottom - top
        let desired = min(compact ? CGFloat(100) : 156, CGFloat(libraryRows.count) * 64)
        var height = layoutContent(width: width, libraryHeight: desired)
        if height > available, desired > 0 {
            height = layoutContent(width: width, libraryHeight: max(min(64, desired), desired - (height - available)))
        }
        let shown = min(height, available)
        viewport.frame = NSRect(x: bounds.midX - width / 2, y: bounds.height - bottom - shown, width: width, height: shown)
        viewport.hasVerticalScroller = height > available
        viewport.isHidden = !isExpanded
        pointer.frame = NSRect(x: bounds.midX - 8, y: viewport.frame.maxY - 1, width: 16, height: 8)
        pointer.isHidden = !isExpanded || !externallyHosted
        content.frame = NSRect(x: 0, y: 0, width: width, height: height)
        // Measuring both candidate heights temporarily resizes the clip view, even when the final size is unchanged.
        if atLibraryEnd {
            scroll.layoutSubtreeIfNeeded()
            scroll.contentView.scroll(to: NSPoint(x: scroll.contentView.bounds.minX,
                y: max(0, rows.bounds.height - scroll.contentView.bounds.height)))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
        content.isHidden = !isExpanded
        content.needsDisplay = true
        footer.frame = NSRect(x: bounds.midX - 56, y: bounds.height - (compact ? 67 : 73), width: 78, height: 34)
        expand.frame = NSRect(x: bounds.midX + 22, y: footer.frame.minY, width: 34, height: 34)
    }
}
