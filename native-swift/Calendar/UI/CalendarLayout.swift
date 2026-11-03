import AppKit

extension CalendarScreen {
    var top: CGFloat { bounds.height < 580 ? 54 : 64 }
    var footer: CGFloat { (bounds.height < 580 ? 84 : 92) + (reservesCompletionBand ? 32 : 0) }
    var hasConflict: Bool { controller.conflict != nil || !controller.syncConflicts.isEmpty }
    var contextualMessage: String {
        if !feedback.isEmpty { return feedback }
        if !controller.syncError.isEmpty { return controller.syncError }
        if controller.schedule.status != "ready" { return controller.syncText }
        return controller.schedule.warning
    }
    func layoutControls(plans supplied: [CalendarPlan]? = nil) {
        let w = gridLeft + gridWidth + 32, titleY = self.titleY
        let navigationY = titleY + headerRows
        for (key,x,width) in [("previous",w-176,28.0),("today",w-144,48),("next",w-92,28)] {
            buttons[key]?.frame = NSRect(x:x,y:navigationY-4,width:width,height:28); buttons[key]?.plain = true
        }
        menuButton.frame = NSRect(x:w-60,y:titleY-4,width:40,height:28)
        buttons["undo"]?.frame = NSRect(x:w-110,y:navigationY+30,width:80,height:26)
        buttons["undo"]?.isHidden = !controller.canUndo
        for key in ["new","register","calendars","refresh","choose","complete","partial","missed","review"] { buttons[key]?.isHidden = true }
        buttons["day"]?.frame = NSRect(x:w-300,y:titleY-4,width:40,height:28)
        buttons["week"]?.frame = NSRect(x:w-255,y:titleY-4,width:65,height:28)
        let statusHeight: CGFloat = contextualMessage.isEmpty && !controller.canUndo ? 0:32
        let conflict = hasConflict
        let timelineY = navigationY+36+statusHeight, conflictHeight: CGFloat = conflict ? 78:0
        for (key,x) in [("keep",32.0),("apply",222)] {
            buttons[key]?.isHidden = !conflict
            buttons[key]?.frame = NSRect(x:gridLeft+x-32,y:timelineY+28,width:key == "keep" ? 186:min(186,gridWidth-186),height:28)
        }
        scroll.frame = NSRect(x:gridLeft,y:timelineY+conflictHeight,width:gridWidth,height:max(90,bounds.height-footer-timelineY-conflictHeight))
        timeline.frame.size = NSSize(width:scroll.contentSize.width,height:timeline.header + 24 * CalendarGeometry.hour)
        timeline.reload(plans: supplied ?? displayedPlans)
        sticky.frame = NSRect(x:scroll.frame.minX,y:scroll.frame.minY,width:scroll.frame.width,height:timeline.header)
        sticky.allDay.frame = NSRect(x:CalendarGeometry.gutter,y:28,width:sticky.bounds.width-CalendarGeometry.gutter,height:sticky.allDay.preferredHeight)
        sticky.needsDisplay = true
        buttons["summary"]?.frame = NSRect(x: gridLeft, y: bounds.height-footer+8, width: 148, height: 28)
        buttons["summary"]?.title = daySummary == nil ? "Resumen del día" : "Volver al calendario"
        scroll.isHidden = daySummary != nil; sticky.isHidden = daySummary != nil
        if let daySummary {
            summaryScroll.frame = scroll.frame
            daySummary.frame.size.width = summaryScroll.contentSize.width
            daySummary.reload()
        }
        layoutEditor()
        layoutContextPanel()
        if let startChoice { startChoice.frame = NSRect(x: bounds.midX-170, y: max(top, bounds.midY-160), width: 340, height: 320) }
        chooser?.frame = NSRect(x:(bounds.width-320)/2,y:top+8,width:320,height:min(380,bounds.height-top-footer-16))
    }
    override public func draw(_ dirtyRect: NSRect) {
        let titleY = self.titleY
        CalendarBackdrop.draw(bounds, dark: style.dark)
        let formatter = DateFormatter(); formatter.locale = Locale(identifier:"es_ES"); formatter.dateFormat = "EEE, d MMM"
        style.text(formatter.string(from:controller.range.start),in:NSRect(x:gridLeft,y:titleY,width:gridWidth-(headerRows > 0 ? 48 : controller.week || bounds.width >= 740 ? 300 : 160),height:24),size:bounds.height < 580 ? 15:18,weight:.medium)
        style.text(contextualMessage,in:NSRect(x:gridLeft,y:titleY+headerRows+32,width:gridWidth-(controller.canUndo ? 92:0),height:26),size:11,color:style.muted)
        if let conflict = controller.conflict?.message ?? controller.syncConflicts.first?.message { style.text(conflict,in:NSRect(x:gridLeft,y:scroll.frame.minY-76,width:gridWidth,height:26),size:11) }
        style.line.setFill(); NSRect(x:gridLeft,y:scroll.frame.minY,width:gridWidth,height:1).fill()
        if daySummary == nil { NSRect(x:gridLeft+CalendarGeometry.gutter,y:scroll.frame.minY,width:1,height:scroll.frame.height).fill() }
    }
}
