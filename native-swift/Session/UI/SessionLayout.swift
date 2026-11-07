import AppKit

extension SessionScreen {
    public override func layout() {
        super.layout()
        layoutCompletion()
        extensionView.frame = NSRect(x: bounds.midX-180, y: bounds.midY-150, width: 360, height: 300)
        let compact = bounds.height <= 580
        let active = reading.snapshot().active != nil
        let immersive = window?.styleMask.contains(.fullScreen) == true
        let preferredSize: CGFloat = immersive ? 520 : compact ? 244 : min(300, max(244, bounds.height - 360))
        let gap: CGFloat = compact ? 1 : preparationContextHeight > 0 ? 4 : 8
        let objectiveHeight: CGFloat = objective.isHidden ? 0 : compact ? 30 : 36
        let modeHeight: CGFloat = compact ? 28 : 35
        let controlHeight: CGFloat = compact ? 40 : 43
        let preparationHeight = active ? 0 : preparationContextHeight
        let formHeight = active ? objectiveHeight + controlHeight + 28 + 3 * gap :
            objectiveHeight + modeHeight + 28 + controlHeight + 4 * gap
            + (preparationHeight > 0 ? preparationHeight + gap : 0)
        let footer = contextBottomBand
        if !active { contextReservedBottom = footer }
        let header: CGFloat = compact ? 36 : 52
        let available = bounds.height - header - footer - formHeight - (contextFooter == nil ? 0 : 56)
        let size = min(preferredSize, bounds.width - 64,
            contextFooter == nil && !immersive ? preferredSize : max(160, available))
        let contentHeight = formHeight + size
            + (contextFooter == nil ? 0 : 56)
        let top = header + (bounds.height - header - footer - contentHeight) / 2
        let objectiveWidth: CGFloat = immersive ? 460 : 340
        objective.frame = NSRect(x: (bounds.width - objectiveWidth) / 2, y: top, width: objectiveWidth, height: objectiveHeight)
        let optionsTop = top + objectiveHeight + gap
        let modesWidth: CGFloat = compact ? 182 : 200
        let optionsWidth = modesWidth + (compact ? 6 : 10) + 144
        let optionsLeft = (bounds.width - optionsWidth) / 2
        buttons["timer"]?.frame = NSRect(x: optionsLeft, y: optionsTop, width: modesWidth / 2, height: modeHeight)
        buttons["stopwatch"]?.frame = NSRect(x: optionsLeft + modesWidth / 2, y: optionsTop, width: modesWidth / 2, height: modeHeight)
        buttons["deep"]?.frame = NSRect(x: optionsLeft + modesWidth + 10, y: optionsTop, width: 72, height: modeHeight)
        buttons["shallow"]?.frame = NSRect(x: optionsLeft + modesWidth + 82, y: optionsTop, width: 72, height: modeHeight)
        positionModeHighlight(animated: false)
        let contextTop = active ? top + objectiveHeight + gap : optionsTop + modeHeight + gap
        let preparationWidth = min(compact ? 260.0 : 300.0, bounds.width - 64)
        preparationContext?.frame = NSRect(x: bounds.midX - preparationWidth / 2,
            y: contextTop, width: preparationWidth, height: preparationHeight)
        dial.frame = NSRect(x: (bounds.width - size) / 2, y: contextTop + (preparationHeight > 0 ? preparationHeight + gap : 0), width: size, height: size)
        let presetTop = dial.frame.maxY + gap
        let presetLeft = (bounds.width - 236) / 2
        for (index, key) in ["25", "50", "90"].enumerated() {
            buttons[key]?.frame = NSRect(x: presetLeft + CGFloat(index * 48), y: presetTop, width: 36, height: 28)
        }
        buttons["edit"]?.frame = NSRect(x: presetLeft + 144, y: presetTop, width: 100, height: 28)
        let controlsTop = active ? presetTop : presetTop + 28 + gap
        buttons["start"]?.frame = NSRect(x: (bounds.width - 294) / 2, y: controlsTop, width: 294, height: controlHeight)
        buttons["pause"]?.frame = NSRect(x: bounds.midX - 118, y: controlsTop + 3.5, width: 112, height: 36)
        buttons["finish"]?.frame = NSRect(x: bounds.midX + 6, y: controlsTop + 3.5, width: 112, height: 36)
        buttons["edit-active"]?.frame = NSRect(x: bounds.midX - 60, y: controlsTop + controlHeight + gap, width: 120, height: 28)
        positionFormDecorations() // after the presets are placed, before the context flow shifts everything together
        layoutContextFlow()
        activeEditor.frame = NSRect(x: bounds.midX - min(180, (bounds.width - 40) / 2),
            y: bounds.midY - 135, width: min(360, bounds.width - 40), height: 270)
    }
}
