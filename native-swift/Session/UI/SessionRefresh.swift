import AppKit

extension SessionScreen {
    public func refresh() {
        let previousMode = dial.stopwatch
        let previousKind = buttons["deep"]?.selected
        let state = reading.snapshot()
        contextRevealPending = false
        let switching = refreshedOnce && (observedActiveID == nil) != (state.active == nil)
        let hiddenBefore = buttons.values.filter(\.isHidden)
        let transition = beginTransition(to: state.active != nil)
        if let editingActiveID, editingActiveID != state.active?.id {
            activeEditor.save.isEnabled = false
            activeEditor.error.stringValue = "La sesión terminó. Copia el texto antes de cerrar."
        }
        if observedActiveID != state.active?.id {
            needsLayout = true
            if state.active == nil, let focused = window?.firstResponder as? NSView,
               [buttons["pause"], buttons["finish"]].contains(where: { $0 === focused }) {
                window?.makeFirstResponder(nil)
            }
            contextScroll.contentView.scroll(to: .zero)
            contextScroll.reflectScrolledClipView(contextScroll.contentView)
        }
        if observedActiveID != nil && state.active == nil { completeFromCurrentState() }
        observedActiveID = state.active?.id
        if let completionExpires, presentationNow() >= completionExpires, note.isHidden {
            completionID = nil; self.completionExpires = nil; message = ""
        }
        configuration = state.configuration
        let preview = state.active == nil ? preparedPreview : nil
        dial.minutes = preview?.minutes ?? state.configuration.minutes
        dial.active = state.active != nil
        dial.prepared = preview != nil && onDurationChange == nil
        dial.stopwatch = (state.active?.mode ?? configuration.mode) == "stopwatch"
        if dial.active || dial.stopwatch || dial.prepared { dial.adjustment(false) }
        dial.paused = state.active?.phase == "paused"
        dial.clockText = dial.stopwatch ? DurationRules.stopwatch(milliseconds: state.elapsedMs)
            : DurationRules.clock(milliseconds: preview.map { Double($0.minutes * 60000) } ?? state.remainingMs)
        if !dial.held, dial.motion == nil { dial.angle = Double(dial.minutes * 2) }
        dial.progress = dial.stopwatch ? state.elapsedMs.truncatingRemainder(dividingBy: 3600000) / 3600000
            : state.active.map { state.elapsedMs / $0.targetMs } ?? 0
        dial.hours = dial.stopwatch ? Int(state.elapsedMs / 3600000) : 0
        dial.kind = state.active?.kind == "shallow" ? "superficial" : "profundo"
        dial.needsDisplay = true
        objective.isEnabled = state.active == nil
        objective.toolTip = state.active?.objective
        objective.isHidden = state.active?.objective.isEmpty == true
        if let active = state.active { objective.stringValue = active.objective }
        else if let onPreparedObjective { objective.stringValue = onPreparedObjective(objective.stringValue) }
        else if let preview { objective.stringValue = preview.objective }
        objective.textColor = SessionStyle.color(dark ? 0.929 : 0.086)
        objective.placeholderAttributedString = NSAttributedString(string: "¿En qué vas a trabajar?",
            attributes: [.font: NSFont.systemFont(ofSize: 14, weight: .regular),
                         .foregroundColor: SessionStyle.color(dark ? 0.667 : 0.38)])
        objective.dark = dark
        objective.backgroundColor = SessionStyle.color(dark ? 0.114 : 0.937)
        for (key, button) in buttons {
            button.dark = dark
            if ["start", "pause", "finish"].contains(key) {
                button.isHidden = key == "start" ? state.active != nil : state.active == nil
                button.isEnabled = true
            } else { button.isEnabled = state.active == nil && (preview == nil || onDurationChange != nil) }
            if ["timer", "stopwatch", "25", "50", "90", "edit"].contains(key) { button.isHidden = state.active != nil || (dial.stopwatch && ["25", "50", "90", "edit"].contains(key)) }
            if ["deep", "shallow"].contains(key), onPreparedKindChange != nil { button.isEnabled = state.active == nil }
            button.needsDisplay = true
        }
        buttons["start"]?.title = preview == nil ? "Empezar    ⌘ ↵" : "Empezar bloque    ⌘ ↵"
        buttons["start"]?.setAccessibilityLabel(preview == nil ? "Empezar sesión" : "Empezar bloque del calendario")
        refreshCompletion()
        buttons["edit-active"]?.isHidden = state.active == nil || !activeEditor.isHidden
        buttons["edit-active"]?.isEnabled = state.active != nil
        if !activeEditor.isHidden {
            for key in ["start", "pause", "finish"] { buttons[key]?.isEnabled = false }
        }
        activeEditor.dark = dark
        if state.active != nil { extensionView.isHidden = true }
        extensionView.applyAppearance(dark)
        if !extensionView.isHidden { for button in buttons.values { button.isEnabled = false } }
        buttons["pause"]?.title = dial.paused ? "Continuar" : "Pausar"
        buttons["pause"]?.setAccessibilityLabel(dial.paused ? "Continuar sesión" : "Pausar sesión")
        buttons["timer"]?.selected = !dial.stopwatch
        buttons["stopwatch"]?.selected = dial.stopwatch
        buttons["deep"]?.selected = (preview?.kind ?? configuration.kind) == "deep"
        buttons["shallow"]?.selected = (preview?.kind ?? configuration.kind) == "shallow"
        buttons["deep"]?.isHidden = state.active != nil
        buttons["shallow"]?.isHidden = state.active != nil
        positionModeHighlight(animated: previousMode != dial.stopwatch || previousKind != buttons["deep"]?.selected)
        dial.isHidden = !extensionView.isHidden
        if !extensionView.isHidden {
            objective.isHidden = true; modeHighlight.isHidden = true; kindHighlight.isHidden = true
            modeTrack.isHidden = true; presetDots.isHidden = true
            for button in buttons.values { button.isHidden = true }
        }
        // Controls hidden by this refresh were captured for their departure already; end any entrance or blur
        // still running on them (a quick reversal, or switching to the stopwatch while presets enter).
        for view in Array(buttons.values) + [modeTrack, presetDots, modeHighlight, kindHighlight, objective]
            where view.isHidden && (view.layer?.animationKeys()?.isEmpty == false || !view.contentFilters.isEmpty) { Motion.settle(view) }
        if switching {
            let now = ProcessInfo.processInfo.systemUptime
            transitionStartedAt = switchRequestedAt.map { now - $0 < 1 } == true ? now : nil
            switchRequestedAt = nil
            arrivedControls = hiddenBefore.filter { !$0.isHidden }
        }
        contextBody.needsDisplay = true
        needsDisplay = true
        finishTransition(transition)
        onPresentationChange()
    }
}
