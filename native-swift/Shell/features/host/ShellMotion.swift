import AppKit
import QuartzCore

extension ShellHostView {
    /// Model state is final immediately; the shared fade continues from what is drawn.
    func transition(_ content: NSView, to opacity: Float, duration: Double) {
        Motion.fade(content, to: opacity, duration: duration)
    }
    func finishSoundDismissal(generation: Int) {
        guard soundGeneration == generation, soundClosing else { return }
        soundOverlay.isHidden = true; soundOverlay.layer?.removeAnimation(forKey: Motion.fadeKey)
        soundOverlay.layer?.removeAnimation(forKey: Motion.revealKey); Motion.removeBlur(soundOverlay)
        soundOverlay.alphaValue = 1; soundClosing = false
    }
}
