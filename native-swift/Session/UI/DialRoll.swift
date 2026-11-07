import AppKit

/// One digit moving inside its cell between two offset/opacity states on the snappy spring.
/// Separate opacity curves: the leaving digit is gone by 35 % of the travel and the arriving one fades in from
/// 20 % to 70 %, so their segments overlap only briefly and faintly instead of mixing into an unreadable glyph.
struct DialRollTrack {
    let digit: Int
    let from: (offset: CGFloat, alpha: CGFloat)
    let to: (offset: CGFloat, alpha: CGFloat)
    let start: Double
    func glyph(at time: Double) -> DialScreen.Glyph {
        let p = CGFloat(MotionSpring.snappy.value(at: time - start))
        return DialScreen.Glyph(digit: digit, offset: from.offset + (to.offset - from.offset) * p,
                                alpha: min(1, max(0, from.alpha + (to.alpha - from.alpha) * fade(p))))
    }
    private func fade(_ p: CGFloat) -> CGFloat {
        entering ? min(1, max(0, (p - 0.2) / 0.5)) : min(1, max(0, p / 0.35))
    }
    func finished(at time: Double) -> Bool { time - start >= MotionSpring.snappy.settlingDuration }
    var entering: Bool { to.alpha == 1 }
}

extension NativeDial {
    static let rollTravel: CGFloat = 34, rollStagger = Motion.Stagger.digits

    /// Discrete preparation changes (presets, Deshacer, returning after a session) roll the digits that change,
    /// starting from what is drawn, so a retarget mid-roll never jumps. A running clock, the stopwatch, direct
    /// manipulation (drag, wheel, keys), editing and Reduce Motion change in place.
    func beginRoll(from previous: String, modeChanged: Bool = false) {
        // What the screen shows: the last frame drawn (a frame computed after it but not drawn yet is not seen).
        let direct = changingInPlace
        let current = drawnText == nil ? [:] : drawnRoll?.cells ?? [:]
        let shown = drawnText ?? previous
        // Nothing drawn yet (the first refresh): there is nothing to roll from.
        guard drawnText != nil, !direct, !modeChanged, !active, !stopwatch, !held, editor.isHidden, shown.count == clockText.count,
              !reduceMotion, Motion.canAnimate(self) else { settleRoll(); return }
        // A rolling frame still rendering belongs to the previous target: it must not be shown after this one.
        frames.supersede()
        // Odometer direction: a larger value rolls up from below, a smaller one comes down from above.
        let direction: CGFloat = Self.value(clockText) >= Self.value(shown) ? 1 : -1
        if !rollClock.running {
            rollClock.start(for: self, frame: { [weak self] time in self?.advanceRoll(at: time) ?? false },
                            stop: { [weak self] in self?.settleRoll() })
        }
        let base = rollClock.now
        var tracks = rollTracks, order = 0.0
        // Only the minutes/hours prefix is drawn as rolling cells; seconds never get tracks.
        let rolling = clockText.lastIndex(of: ":").map { clockText.distance(from: clockText.startIndex, to: $0) } ?? clockText.count
        for (position, (old, new)) in zip(shown, clockText).enumerated() where position < rolling {
            guard let digit = new.wholeNumberValue else { continue }
            let target = rollTracks[position]?.last(where: \.entering)?.digit ?? old.wholeNumberValue
            guard target != digit else { continue }
            let glyphs = current[position] ?? old.wholeNumberValue.map { [DialScreen.Glyph(digit: $0, offset: 0, alpha: 1)] } ?? []
            let start = base + order * Self.rollStagger
            order += 1
            // A reversal mid-roll brings the digit that is still leaving back from where it is drawn (even once it
            // has faded out), instead of a second copy entering from the opposite side.
            let leaving = glyphs.lastIndex { $0.digit == digit }
            let visible = glyphs.enumerated().filter { $0.element.alpha > 0.01 || $0.offset == leaving }.map(\.element)
            let returning = visible.lastIndex { $0.digit == digit }
            tracks[position] = visible.enumerated().map { index, glyph in
                DialRollTrack(digit: glyph.digit, from: (glyph.offset, glyph.alpha),
                              to: index == returning ? (0, 1) : (-direction * Self.rollTravel, 0), start: start)
            } + (returning == nil ? [DialRollTrack(digit: digit, from: (direction * Self.rollTravel, 0), to: (0, 1), start: start)] : [])
        }
        // Cells whose digit no longer exists in the new text settle at once.
        tracks = tracks.filter { position, _ in position < clockText.count && Array(clockText)[position].isNumber }
        guard !tracks.isEmpty else { settleRoll(); return }
        rollTracks = tracks
        advanceRoll(at: base)
    }

    @discardableResult func advanceRoll(at time: Double) -> Bool {
        guard !active, editor.isHidden else { return false }
        rollTracks = rollTracks.filter { _, tracks in !tracks.allSatisfy { $0.finished(at: time) } }
        roll = rollTracks.isEmpty ? nil : DialScreen.Roll(cells: rollTracks.mapValues { $0.map { $0.glyph(at: time) } })
        // While a rolling frame renders off the main thread, redrawing would only repaint the same image: its
        // arrival asks for the next draw, which requests the newest frame. A slow GPU thus lowers the frame rate
        // of the roll without changing its timing.
        if !rendering || roll == nil { needsDisplay = true }
        return roll != nil
    }

    func settleRoll() {
        let rollAlive = roll != nil || !rollTracks.isEmpty || frames.rollPending
        rollClock.cancel(); rollTracks = [:]
        // A rolling frame still on the GPU or waiting for a draw shows a moment that is over (the roll ended or was
        // cancelled, by Reduce Motion or hiding): it is dropped, and no image stays held for a draw that may not come.
        // Only when something of a roll is alive: a non-rolling change (dragging, typing) settles too, and must not
        // keep dropping the frame that is about to show it.
        if rollAlive { frames.supersede(dropArrived: true) }
        // Hidden or Reduce Motion: no rolling frame stays as "drawn", so the next draw (on reappearing) is settled at once.
        if reduceMotion || !Motion.canAnimate(self) { frames.drawnRoll = nil }
        if roll != nil { roll = nil; needsDisplay = true }
    }

    static func value(_ text: String) -> Int { Int(text.filter(\.isNumber)) ?? 0 }
}
