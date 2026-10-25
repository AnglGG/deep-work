import AppKit

extension CalendarScreen {
    var top: CGFloat { bounds.height < 580 ? 54 : 64 }
    var footer: CGFloat { (bounds.height < 580 ? 48 : 56) + (reservesCompletionBand ? 32 : 0) }
    var hasConflict: Bool { controller.conflict != nil || !controller.syncConflicts.isEmpty }
    var contextualMessage: String {
        if !feedback.isEmpty { return feedback }
        if !controller.syncError.isEmpty { return controller.syncError }
        if controller.schedule.status != "ready" { return controller.syncText }
        return controller.schedule.warning
    }
    func layoutControls(plans supplied: [CalendarPlan]? = nil) {
        let w = bounds.width, titleY: CGFloat = bounds.height < 580 ? 66:72
        for (key,x,width) in [("previous",w-176,28.0),("today",w-144,48),("next",w-92,28)] {
            buttons[key]?.frame = NSRect(x:x,y:titleY-4,width:width,height:28); buttons[key]?.plain = true
        }
        menuButton.frame = NSRect(x:w-60,y:titleY-4,width:40,height:28)
        buttons["undo"]?.frame = NSRect(x:w-110,y:titleY+30,width:80,height:26)
        buttons["undo"]?.isHidden = !controller.canUndo
        for key in ["new","register","calendars","refresh","choose","complete","partial","missed","review"] { buttons[key]?.isHidden = true }
        buttons["day"]?.frame = NSRect(x:w-300,y:titleY-4,width:40,height:28)
        buttons["week"]?.frame = NSRect(x:w-255,y:titleY-4,width:65,height:28)
        let statusHeight: CGFloat = contextualMessage.isEmpty && !controller.canUndo ? 0:32
        let conflict = hasConflict
        let timelineY = titleY+36+statusHeight, conflictHeight: CGFloat = conflict ? 78:0
        for (key,x) in [("keep",32.0),("apply",222)] {
            buttons[key]?.isHidden = !conflict
            buttons[key]?.frame = NSRect(x:x,y:timelineY+28,width:key == "keep" ? 186:min(186,w-250),height:28)
        }
        scroll.frame = NSRect(x:32,y:timelineY+conflictHeight,width:w-64,height:max(90,bounds.height-footer-timelineY-conflictHeight))
        timeline.frame.size = NSSize(width:scroll.contentSize.width,height:max(1586,timeline.nodes.map { $0.frame.maxY }.max() ?? 0))
        sticky.frame = NSRect(x:scroll.frame.minX+42,y:scroll.frame.minY,width:scroll.frame.width-42,height:controller.week ? 28:50)
        sticky.needsDisplay = true
        editor?.frame = NSRect(x:(w-min(360,w-40))/2,y:top+8,width:min(360,w-40),height:min(470,bounds.height-top-(bounds.height < 580 ? 48:56)-8))
        chooser?.frame = NSRect(x:max(20,w-300),y:top+34,width:276,height:min(340,bounds.height-top-footer-44))
    }
    override public func draw(_ dirtyRect: NSRect) {
        let titleY: CGFloat = bounds.height < 580 ? 66:72
        CalendarBackdrop.draw(bounds, dark: style.dark)
        let formatter = DateFormatter(); formatter.locale = Locale(identifier:"es_ES"); formatter.dateFormat = "EEE, d MMM"
        style.text(formatter.string(from:controller.range.start),in:NSRect(x:32,y:titleY,width:bounds.width-220,height:24),size:bounds.height < 580 ? 15:18,weight:.medium)
        style.text(contextualMessage,in:NSRect(x:32,y:titleY+32,width:bounds.width-(controller.canUndo ? 156:64),height:26),size:11,color:style.muted)
        if let conflict = controller.conflict?.message ?? controller.syncConflicts.first?.message { style.text(conflict,in:NSRect(x:32,y:scroll.frame.minY-76,width:bounds.width-64,height:26),size:11) }
        style.line.setFill(); NSRect(x:32,y:scroll.frame.minY,width:bounds.width-64,height:1).fill()
        NSRect(x:74,y:scroll.frame.minY,width:1,height:scroll.frame.height).fill()
    }
}
