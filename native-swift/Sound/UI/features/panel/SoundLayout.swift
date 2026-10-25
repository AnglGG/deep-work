import AppKit

extension SoundPanel {
    func arrange() {
        let compact = bounds.height <= 560
        footer.isHidden = externallyHosted; expand.isHidden = externallyHosted
        let width = min(CGFloat(352), bounds.width - 40)
        let bottom: CGFloat = externallyHosted ? (compact ? 47 : 52) + (reservesCompletionBand ? 32 : 0) : 86
        let available = bounds.height - bottom - 12
        let desired = min(compact ? CGFloat(100) : 156, CGFloat(libraryRows.count) * 64)
        var height = layoutContent(width: width, libraryHeight: desired)
        if height > available, desired > 0 {
            height = layoutContent(width: width, libraryHeight: max(min(64, desired), desired - (height - available)))
        }
        viewport.frame = NSRect(x: bounds.midX - width / 2, y: 12, width: width, height: min(height, available))
        viewport.hasVerticalScroller = height > available
        viewport.isHidden = !isExpanded
        content.frame = NSRect(x: 0, y: 0, width: width, height: height)
        content.isHidden = !isExpanded
        content.needsDisplay = true
        footer.frame = NSRect(x: bounds.midX - 56, y: bounds.height - (compact ? 67 : 73), width: 78, height: 34)
        expand.frame = NSRect(x: bounds.midX + 22, y: footer.frame.minY, width: 34, height: 34)
    }
}
