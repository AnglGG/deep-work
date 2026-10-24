import AppKit

extension CalendarScreen {
    var top: CGFloat { bounds.height < 580 ? 54 : 64 }
    var footer: CGFloat { bounds.height < 580 ? 80 : 88 }
    var hasConflict: Bool { controller.conflict != nil || !controller.syncConflicts.isEmpty }
    func layoutControls() {
        let w = bounds.width, compact = bounds.height < 580
        let titleY: CGFloat = compact ? 66:72, toolsY: CGFloat = compact ? 96:108
        let timelineY: CGFloat = compact ? 200:222
        for (key,x,width) in [("previous",w-128,28.0),("today",w-96,48),("next",w-44,28)] {
            buttons[key]?.frame = NSRect(x:x,y:titleY-4,width:width,height:28); buttons[key]?.plain = true
        }
        var x: CGFloat = 32
        for (key,width) in [("new",104.0),("undo",80),("calendars",90),("refresh",82)] {
            buttons[key]?.frame = NSRect(x:x,y:toolsY,width:width,height:28); x += width+6
        }
        if w < 480 {
            x = 32
            for (key,width) in [("new",94.0),("undo",68),("calendars",88),("refresh",88)] {
                buttons[key]?.frame = NSRect(x:x,y:toolsY,width:width,height:28); x += width+4
            }
        }
        buttons["day"]?.frame = NSRect(x:w-300,y:titleY-4,width:40,height:28)
        buttons["week"]?.frame = NSRect(x:w-255,y:titleY-4,width:65,height:28)
        buttons["choose"]?.plain = true
        buttons["choose"]?.frame = NSRect(x:bounds.width-204,y:compact ? 158:176,width:42,height:26)
        buttons["choose"]?.isEnabled = !controller.plans().isEmpty
        let conflictHeight: CGFloat = hasConflict ? 78:0
        for (key,x) in [("keep",32.0),("apply",222)] {
            buttons[key]?.isHidden = !hasConflict
            buttons[key]?.frame = NSRect(x:x,y:timelineY+28,width:key == "keep" ? 186:min(186,w-250),height:28)
        }
        let bottom = bounds.height-footer-57
        scroll.frame = NSRect(x:32,y:timelineY+conflictHeight,width:w-64,height:max(90,bottom-timelineY-conflictHeight))
        timeline.frame.size = NSSize(width:scroll.contentSize.width,height:1586)
        let reviewY = bounds.height-footer-17
        var reviewX: CGFloat = 32
        let result = selected.flatMap { e in controller.plans().first { $0.key == e.planKey } }?.outcome
        for (key,width) in [("complete",112.0),("partial",74),("missed",84),("review",85)] {
            buttons[key]?.frame = NSRect(x:reviewX,y:reviewY,width:width,height:30); reviewX += width+5
            buttons[key]?.isEnabled = selected != nil && selectedSegment == nil
            buttons[key]?.plain = key != "complete"; buttons[key]?.completed = key == "complete" && result == "complete"
            if key == "review" { buttons[key]?.isHidden = result == nil || w < 480 }
        }
        sticky.frame = NSRect(x:scroll.frame.minX+42,y:scroll.frame.minY,width:scroll.frame.width-42,height:controller.week ? 28:50)
        sticky.needsDisplay = true
        editor?.frame = NSRect(x:(w-min(340,w-40))/2,y:top+10,width:min(340,w-40),height:min(470,bounds.height-top-footer-10))
        chooser?.frame = NSRect(x:max(20,w-300),y:top+58,width:276,height:min(340,bounds.height-top-footer-68))
    }
    override public func draw(_ dirtyRect: NSRect) {
        let compact = bounds.height < 580, titleY: CGFloat = compact ? 66:72
        let colors = style.dark ? [NSColor(white:0.145,alpha:1),NSColor(white:0.067,alpha:1),NSColor(white:0.035,alpha:1)] : [NSColor.white,NSColor(white:0.98,alpha:1),NSColor(white:0.914,alpha:1)]
        NSGradient(colors:colors)?.draw(in:bounds,angle:90)
        let formatter = DateFormatter(); formatter.locale = Locale(identifier:"es_ES"); formatter.dateFormat = "EEE, d MMM"
        style.text(formatter.string(from:controller.range.start),in:NSRect(x:32,y:titleY,width:bounds.width-180,height:24),size:compact ? 15:18,weight:.medium)
        style.text(feedback.isEmpty ? controller.syncText:feedback,in:NSRect(x:32,y:compact ? 132:146,width:bounds.width-64,height:24),size:11,color:style.muted)
        let progress=controller.priorityProgress, summaryY: CGFloat = compact ? 164:182
        style.text("\(progress.completed) de \(progress.total) prioridades completadas",in:NSRect(x:32,y:summaryY,width:bounds.width-64,height:20))
        let planned=controller.plans().reduce(0.0){$0+(CalendarDates.parse($1.event.end)!.timeIntervalSince(CalendarDates.parse($1.event.start)!)*1000)}
        style.text(CalendarFormat.duration(planned)+" previstos",in:NSRect(x:bounds.width-147,y:summaryY,width:115,height:20),color:style.muted)
        let width=(bounds.width-68)/CGFloat(max(1,progress.total))
        for index in 0..<max(1,progress.total) { (index<progress.completed ? style.success:style.line).setFill(); NSBezierPath(roundedRect:NSRect(x:32+CGFloat(index)*(width+4),y:summaryY+23,width:width,height:3),xRadius:1.5,yRadius:1.5).fill() }
        if hasConflict {style.text(controller.conflict?.message ?? controller.syncConflicts.first?.message ?? "",in:NSRect(x:32,y:summaryY+40,width:bounds.width-64,height:26),size:11)}
        let review = selected.flatMap { event in controller.plans().first { $0.key == event.planKey } }
        let title = review.map { "¿Has terminado «" + ($0.expectation.isEmpty ? $0.event.title : $0.expectation) + "»?" } ?? "Elige un bloque para revisarlo"
        style.text(title,in:NSRect(x:32,y:bounds.height-footer-47,width:bounds.width-64,height:30),size:13,weight:.medium)
        style.text(CalendarFormat.feedback(review),in:NSRect(x:32,y:bounds.height-footer+23,width:bounds.width-64,height:18),size:11,color:style.muted)
    }
}
