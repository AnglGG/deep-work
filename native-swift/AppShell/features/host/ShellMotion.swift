import AppKit
import QuartzCore

extension ShellHostView {
    /// Model state is final immediately; one keyed presentation animation can be replaced mid-flight.
    func transition(_ content: NSView, to opacity: Float, duration: Double) {
        content.wantsLayer = true
        let from = content.layer?.presentation()?.opacity ?? (opacity == 1 ? 0 : 1)
        content.layer?.removeAnimation(forKey: "reveal")
        CATransaction.begin(); CATransaction.setDisableActions(true)
        content.alphaValue = CGFloat(opacity)
        CATransaction.commit()
        guard !reduceMotion(), window?.isVisible == true, !isHiddenOrHasHiddenAncestor else { return }
        let motion = CABasicAnimation(keyPath: "opacity")
        motion.fromValue = from; motion.toValue = opacity; motion.duration = duration
        motion.timingFunction = CAMediaTimingFunction(name: .easeOut)
        content.layer?.add(motion, forKey: "reveal")
    }
    func finishSoundDismissal(generation: Int) {
        guard soundGeneration == generation, soundClosing else { return }
        soundOverlay.isHidden = true; soundOverlay.layer?.removeAnimation(forKey: "reveal")
        soundOverlay.alphaValue = 1; soundClosing = false
    }
}
