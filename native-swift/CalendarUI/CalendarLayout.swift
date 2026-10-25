import AppKit

extension CalendarScreen {
    var top: CGFloat { bounds.height < 580 ? 54 : 64 }
    var footer: CGFloat { (bounds.height < 580 ? 48 : 56) + (reservesCompletionBand ? 32 : 0) }
    func progressSummaryWidth(_ progress: (completed: Int, total: Int)) -> CGFloat {
        let text = progress.total == 0 ? "Elige tus prioridades" : "\(progress.completed) de \(progress.total) prioridades completadas"
        return (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12)]).width
    }
    var hasConflict: Bool { controller.conflict != nil || !controller.syncConflicts.isEmpty }
    func layoutControls(plans supplied: [CalendarPlan]? = nil) {
        let plans = supplied ?? controller.plans(), progress = controller.priorityProgress(in: plans)
        let review = reviewPlan(in: plans)
        let w = bounds.width, compact = bounds.height < 580
        let titleY: CGFloat = compact ? 66:72, toolsY: CGFloat = compact ? 96:108
        let timelineY: CGFloat = compact ? 197.5:219.5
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
        buttons["choose"]?.frame = NSRect(x:progressSummaryWidth(progress) + 40,y:compact ? 158:176,width:42,height:26)
        buttons["choose"]?.isEnabled = !plans.isEmpty
        let conflict = hasConflict
        let conflictHeight: CGFloat = conflict ? 78:0
        for (key,x) in [("keep",32.0),("apply",222)] {
            buttons[key]?.isHidden = !conflict
            buttons[key]?.frame = NSRect(x:x,y:timelineY+28,width:key == "keep" ? 186:min(186,w-250),height:28)
        }
        let reviewing = review != nil
        let bottom = bounds.height - footer - (reviewing ? 100 : 0)
        scroll.frame = NSRect(x:32,y:timelineY+conflictHeight,width:w-64,height:max(90,bottom-timelineY-conflictHeight))
        timeline.frame.size = NSSize(width:scroll.contentSize.width,height:max(1586,timeline.nodes.map { $0.frame.maxY }.max() ?? 0))
        let reviewY = bounds.height-footer-48
        var reviewX: CGFloat = 32
        let result = review?.outcome
        for (key,width) in [("complete",112.0),("partial",74),("missed",84),("review",85)] {
            buttons[key]?.frame = NSRect(x:reviewX,y:reviewY,width:width,height:30); reviewX += width+5
            buttons[key]?.isHidden = !reviewing
            buttons[key]?.isEnabled = selectedSegment == nil
            buttons[key]?.plain = key != "complete"; buttons[key]?.completed = key == "complete" && result == "complete"
            if key == "review" { buttons[key]?.isHidden = !reviewing || result == nil }
        }
        sticky.frame = NSRect(x:scroll.frame.minX+42,y:scroll.frame.minY,width:scroll.frame.width-42,height:controller.week ? 28:50)
        sticky.needsDisplay = true
        editor?.frame = NSRect(x:(w-min(340,w-40))/2,y:top+10,width:min(340,w-40),height:min(470,bounds.height-top-footer-10))
        chooser?.frame = NSRect(x:max(20,w-300),y:top+58,width:276,height:min(340,bounds.height-top-footer-68))
    }
    override public func draw(_ dirtyRect: NSRect) {
        let compact = bounds.height < 580, titleY: CGFloat = compact ? 66:72
        CalendarBackdrop.draw(bounds, dark: style.dark)
        let formatter = DateFormatter(); formatter.locale = Locale(identifier:"es_ES"); formatter.dateFormat = "EEE, d MMM"
        style.text(formatter.string(from:controller.range.start),in:NSRect(x:32,y:titleY,width:bounds.width-180,height:24),size:compact ? 15:18,weight:.medium)
        style.text(feedback.isEmpty ? controller.syncText:feedback,in:NSRect(x:32,y:compact ? 132:146,width:bounds.width-64,height:24),size:11,color:style.muted)
        let plans = controller.plans(), progress = controller.priorityProgress(in: plans)
        let summaryY: CGFloat = compact ? 164:182
        style.text(progress.total == 0 ? "Elige tus prioridades" : "\(progress.completed) de \(progress.total) prioridades completadas",in:NSRect(x:32,y:summaryY,width:bounds.width-64,height:20))
        let planned=plans.reduce(0.0){$0+(CalendarDates.parse($1.event.end)!.timeIntervalSince(CalendarDates.parse($1.event.start)!)*1000)}
        style.text(CalendarFormat.duration(planned)+" previstos",in:NSRect(x:compact ? progressSummaryWidth(progress)+90:bounds.width-147,y:summaryY,width:115,height:20),color:style.muted)
        let width=(bounds.width-68)/CGFloat(max(1,progress.total))
        for index in 0..<progress.total { (index<progress.completed ? style.success:style.line).setFill(); NSBezierPath(roundedRect:NSRect(x:32+CGFloat(index)*(width+4),y:summaryY+23,width:width,height:3),xRadius:1.5,yRadius:1.5).fill() }
        if let conflict = controller.conflict?.message ?? controller.syncConflicts.first?.message {style.text(conflict,in:NSRect(x:32,y:summaryY+40,width:bounds.width-64,height:26),size:11)}
        style.line.setFill()
        NSRect(x:32,y:scroll.frame.minY,width:bounds.width-64,height:1).fill()
        NSRect(x:74,y:scroll.frame.minY,width:1,height:scroll.frame.height).fill()
        if let review = reviewPlan(in: plans) { drawReview(review) }
    }
}
