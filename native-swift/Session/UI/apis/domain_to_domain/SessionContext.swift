import AppKit

extension SessionScreen {
    /// Injected presentation only. Calendar keeps policy, queries and event state.
    public func setPreparationContext(_ view: NSView, height: CGFloat, hidden: Bool = false) {
        let height = max(0, height), hidden = hidden || height == 0
        guard preparationContext !== view || preparationContextHeight != height || view.isHidden != hidden else { return }
        if preparationContext !== view {
            preparationContext?.removeFromSuperview(); preparationContext = view
            (contextFooter == nil ? self : contextBody).addSubview(view)
        }
        preparationContextHeight = height
        preparationContextChanges(view, hidden: hidden)
        // Hidden views never keep motion: its departure is already captured, so an unfinished entrance ends now.
        if hidden && !view.isHidden { Motion.settle(view) }
        let appearing = view.isHidden && !hidden
        view.isHidden = hidden
        needsLayout = true
        if appearing { revealPreparationContext(view) }
    }
    /// The primary form and the secondary disclosure share one scrolling flow.
    /// Completion controls stay outside it, in the reserved toast/note band.
    public func setContextFlow(_ view: NSView?, height: CGFloat) {
        guard contextFooter !== view || contextFooterHeight != height else { return }
        contextFooter?.removeFromSuperview(); contextFooter = view; contextFooterHeight = height
        if contextScroll.superview == nil {
            contextScroll.drawsBackground = false; contextScroll.hasVerticalScroller = true
            contextBody.owner = self
            contextScroll.documentView = contextBody; addSubview(contextScroll, positioned: .below, relativeTo: note)
        }
        let parent = view == nil ? self : contextBody
        for control in [objective, dial, modeTrack, presetDots, modeHighlight, kindHighlight] + ["timer","stopwatch","deep","shallow","25","50","90","edit","start","pause","finish","edit-active"].compactMap({ buttons[$0] as NSView? }) {
            if control.superview !== parent { parent.addSubview(control) }
        }
        if let preparationContext, preparationContext.superview !== parent { parent.addSubview(preparationContext) }
        if let view { contextBody.addSubview(view) }
        contextScroll.isHidden = view == nil; needsLayout = true
    }
    public func revealContextFlow() {
        layoutSubtreeIfNeeded()
        if let contextFooter { contextBody.scrollToVisible(contextFooter.frame) }
    }
    public var primaryActionFrame: NSRect {
        guard let button = buttons["start"] else { return .zero }
        return convert(button.bounds, from: button)
    }
}
final class SessionContextBody: NSView {
    weak var owner: SessionScreen?
    override var isFlipped: Bool { true }
    override func mouseDown(with event: NSEvent) { owner?.mouseDown(with: event) }
}
