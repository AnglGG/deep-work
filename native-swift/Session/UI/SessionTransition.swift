import AppKit

/// Start and finish change which controls exist. Model state and layout are final at once; only the
/// presentation moves: leaving controls dissolve, the dial and objective glide, arriving controls enter by row.
struct SessionTransition {
    let starting: Bool
    let dial: NSRect
    let objective: NSRect?
}

extension SessionScreen {
    static let preparationRows = [["timer", "stopwatch", "deep", "shallow"], ["25", "50", "90", "edit"], ["start"]]
    static let sessionRows = [["pause", "finish"], ["edit-active"]]

    func beginTransition(to active: Bool) -> SessionTransition? {
        defer { refreshedOnce = true }
        guard refreshedOnce, (observedActiveID == nil) == active, Motion.canAnimate(self), extensionView.isHidden else { return nil }
        // Rows leave top to bottom, 18 ms apart, as in the approved prototype: what was clicked is gone by ~160 ms.
        var leaving: [[NSView]] = (active ? Self.preparationRows : Self.sessionRows).map { $0.compactMap { buttons[$0] } }
        if active {
            leaving[0] = [modeTrack, modeHighlight, kindHighlight] + leaving[0]
            leaving[1] += [presetDots] + [preparationContext].compactMap { $0 }
            leaving[2] += ["undo", "note"].compactMap { buttons[$0] }
            leaving.insert(objective.stringValue.isEmpty ? [objective] : [], at: 0)
        }
        Motion.dissolve(rows: leaving, in: self, stagger: Motion.Stagger.leaving)
        return SessionTransition(starting: active, dial: dial.frame, objective: objective.isHidden ? nil : objective.frame)
    }

    func finishTransition(_ transition: SessionTransition?) {
        let contextShown = contextShownForFinish
        contextShownForFinish = false
        guard let transition else { return }
        layoutSubtreeIfNeeded()
        Motion.move(dial, from: transition.dial, delay: 0.04)
        if let previous = transition.objective, !objective.isHidden { Motion.move(objective, from: previous, delay: 0.04) }
        var rows: [[NSView]] = (transition.starting ? Self.sessionRows : Self.preparationRows).map { $0.compactMap { buttons[$0] } }
        if !transition.starting {
            // The composition may show its context right after this refresh; the next refresh ends the window.
            contextRevealPending = true
            rows[0] = [modeTrack, modeHighlight, kindHighlight] + rows[0]
            rows[1].append(presetDots)
            // The composition may have shown the context just before this refresh; it enters with the presets.
            if contextShown, let context = preparationContext { rows[1].append(context) }
            if transition.objective == nil { rows.insert([objective], at: 0) }
            rows.append(["undo", "note"].compactMap { buttons[$0] })
            if let presets = rows.firstIndex(where: { $0.contains { $0 === buttons["25"] } }) {
                presetsRowAt = ProcessInfo.processInfo.systemUptime + Self.rowDelay(presets)
            }
        }
        // Shapes without text (track, capsules, dots) gain nothing visible from a blur: only content blurs,
        // which keeps the number of live Core Image passes low while the rows overlap.
        let shapes: [NSView] = [modeTrack, modeHighlight, kindHighlight, presetDots]
        for (index, row) in rows.enumerated() {
            for view in row where !view.isHidden {
                let blur: CGFloat = shapes.contains { $0 === view } ? 0 : 5
                Motion.reveal(view, delay: Self.rowDelay(index), blur: blur, rise: 6, spring: .smooth)
            }
        }
    }

    /// Same timing as the approved prototype: departures stagger 18 ms, the dial glides after 40 ms,
    /// arriving rows start at 150 ms and follow every 60 ms on the smooth spring.
    static func rowDelay(_ row: Int) -> Double { 0.15 + Double(row) * Motion.Stagger.rows }

    /// The composition refreshes the preparation context before the session, so a context change can arrive
    /// while the screen still shows the previous state. Hiding it for a start leaves with the presets row;
    /// showing it for a finish is deferred to that finish's rows. Any other change is immediate.
    func preparationContextChanges(_ view: NSView, hidden: Bool) {
        guard view.isHidden != hidden, refreshedOnce, Motion.canAnimate(self), extensionView.isHidden else { return }
        let starting = observedActiveID == nil && reading.snapshot().active != nil
        let finishing = observedActiveID != nil && reading.snapshot().active == nil
        if hidden, starting { Motion.dissolve(rows: [[], [], [view]], in: self, stagger: Motion.Stagger.leaving) }
        if !hidden, finishing { contextShownForFinish = true }
    }

    /// The composition shows the preparation context after the session refresh; when that happens right after
    /// finishing, it enters with the duration presets instead of popping in.
    func revealPreparationContext(_ view: NSView) {
        guard contextRevealPending else { return }
        contextRevealPending = false
        // Joins the presets row on its own schedule, whichever row index the presets ended up in.
        let delay = presetsRowAt.map { max(0, $0 - ProcessInfo.processInfo.systemUptime) } ?? Self.rowDelay(2)
        Motion.reveal(view, delay: delay, blur: 5, rise: 6, spring: .smooth)
        // Showing the context moves the dial and objective down: continue their glide to the new place from
        // where they are drawn, instead of letting the next layout jump them.
        let dialBefore = dial.frame, objectiveBefore = objective.frame
        layoutSubtreeIfNeeded()
        if dial.frame != dialBefore { Motion.move(dial, from: dialBefore) }
        if !objective.isHidden, objective.frame != objectiveBefore { Motion.move(objective, from: objectiveBefore) }
    }
}
