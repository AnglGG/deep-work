import AppKit

extension SessionScreen {
    var contextBottomBand: CGFloat {
        if reading.snapshot().active != nil, let contextReservedBottom { return contextReservedBottom }
        let compact = bounds.height <= 580
        return contextFooter != nil && completionID == nil ? (compact ? 48 : 56) : (compact ? 80 : 88)
    }
    func layoutContextFlow() {
        guard let contextFooter else { return }
        let compact = bounds.height <= 580
        let header: CGFloat = compact ? 36 : 52, footer = contextBottomBand
        contextScroll.frame = NSRect(x: 0, y: header, width: bounds.width, height: bounds.height - header - footer)
        // Form geometry is calculated in window coordinates, then moved into the
        // viewport. A tall preparation/agenda can scroll without covering chrome.
        for control in contextBody.subviews where control !== contextFooter { control.frame.origin.y -= header }
        let bottom = buttons["start"]?.frame.maxY ?? 0
        let width = min(760, bounds.width - 64)
        contextFooter.frame = NSRect(x: (bounds.width - width) / 2, y: bottom + 8, width: width, height: contextFooterHeight)
        contextBody.frame.size = NSSize(width: bounds.width,
            height: max(contextScroll.contentSize.height, contextFooter.frame.maxY + 8))
    }
}
