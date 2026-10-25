import AppKit

extension SessionScreen {
    public override func layout() {
        super.layout()
        layoutCompletion()
        let compact = bounds.height <= 580
        let preferredSize: CGFloat = compact ? 244 : min(300, max(244, bounds.height - 360))
        let gap: CGFloat = compact ? 1 : preparationContextHeight > 0 ? 4 : 8
        let objectiveHeight: CGFloat = compact ? 30 : 36
        let modeHeight: CGFloat = compact ? 28 : 35
        let controlHeight: CGFloat = compact ? 40 : 43
        let formHeight = objectiveHeight + modeHeight + 28 + controlHeight + 4 * gap
            + (preparationContextHeight > 0 ? preparationContextHeight + gap : 0)
        let footer = contextBottomBand
        if reading.snapshot().active == nil { contextReservedBottom = footer }
        let header: CGFloat = compact ? 36 : 52
        let available = bounds.height - header - footer - formHeight - (contextFooter == nil ? 0 : 56)
        if reading.snapshot().active == nil || contextDialSize == nil {
            contextDialSize = contextFooter == nil ? preferredSize : min(preferredSize, max(160, available))
        }
        let size = contextDialSize ?? preferredSize
        let contentHeight = formHeight + size
            + (contextFooter == nil ? 0 : 56)
        let top = header + (bounds.height - header - footer - contentHeight) / 2
        objective.frame = NSRect(x: (bounds.width - 340) / 2, y: top, width: 340, height: objectiveHeight)
        let optionsTop = top + objectiveHeight + gap
        let modesWidth: CGFloat = compact ? 182 : 200
        let optionsWidth = modesWidth + (compact ? 6 : 10) + 128
        let optionsLeft = (bounds.width - optionsWidth) / 2
        buttons["timer"]?.frame = NSRect(x: optionsLeft, y: optionsTop, width: modesWidth / 2, height: modeHeight)
        buttons["stopwatch"]?.frame = NSRect(x: optionsLeft + modesWidth / 2, y: optionsTop, width: modesWidth / 2, height: modeHeight)
        positionModeHighlight(animated: false)
        buttons["deep"]?.frame = NSRect(x: optionsLeft + modesWidth + 10, y: optionsTop, width: 64, height: modeHeight)
        buttons["shallow"]?.frame = NSRect(x: optionsLeft + modesWidth + 74, y: optionsTop, width: 70, height: modeHeight)
        let contextTop = optionsTop + modeHeight + gap
        let preparationWidth = min(compact ? 260.0 : 300.0, bounds.width - 64)
        preparationContext?.frame = NSRect(x: bounds.midX - preparationWidth / 2,
            y: contextTop, width: preparationWidth, height: preparationContextHeight)
        dial.frame = NSRect(x: (bounds.width - size) / 2, y: contextTop + (preparationContextHeight > 0 ? preparationContextHeight + gap : 0), width: size, height: size)
        let presetTop = dial.frame.maxY + gap
        let presetLeft = (bounds.width - 236) / 2
        for (index, key) in ["25", "50", "90"].enumerated() {
            buttons[key]?.frame = NSRect(x: presetLeft + CGFloat(index * 48), y: presetTop, width: 36, height: 28)
        }
        buttons["edit"]?.frame = NSRect(x: presetLeft + 144, y: presetTop, width: 100, height: 28)
        let controlsTop = presetTop + 28 + gap
        buttons["start"]?.frame = NSRect(x: (bounds.width - 294) / 2, y: controlsTop, width: 294, height: controlHeight)
        buttons["pause"]?.frame = NSRect(x: bounds.midX - 118, y: controlsTop + 3.5, width: 112, height: 36)
        buttons["finish"]?.frame = NSRect(x: bounds.midX + 6, y: controlsTop + 3.5, width: 112, height: 36)
        layoutContextFlow()
    }
}
