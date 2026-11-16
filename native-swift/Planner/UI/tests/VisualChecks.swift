import AppKit
@testable import PlannerUI

/// Renders Día / 3 días / Semana, normal and compact, with every layer type and the review panel.
func visualChecks(_ root:URL,_ checks:Checks)throws{
    let sizes:[(String,NSSize)]=[("normal",NSSize(width:960,height:700)),("compact",NSSize(width:640,height:520))]
    for (sizeName,size) in sizes{for mode in PlannerMode.allCases{
        let view=PlannerView(state:state(mode));view.frame=NSRect(origin:.zero,size:size)
        let window=host(view);view.scroll(toHour:7)
        let name="light-\(sizeName)-\(mode == .day ? "day":mode == .threeDays ? "3days":"week")"
        if mode == .day{view.grid.hover(at:NSPoint(x:view.grid.itemViews["sem"]!.frame.midX,y:view.grid.itemViews["sem"]!.frame.minY+10))}
        try snapshot(view,root.appendingPathComponent(name+".png"))
        // Layout checks on the rendered view.
        let views=Array(view.grid.itemViews.values)
        try checks.check(name+" items overlap only as a cascade",views.allSatisfy{a in views.allSatisfy{b in a===b || !a.frame.insetBy(dx:0.5,dy:0.5).intersects(b.frame.insetBy(dx:0.5,dy:0.5)) ||
            (a.placement.cascaded && b.placement.cascaded && a.placement.lane != b.placement.lane)}})
        try checks.check(name+" items stay inside their day column",views.allSatisfy{v in v.frame.minX>=view.grid.geometry.columnX(v.placement.day)+5-0.5 && v.frame.maxX<=view.grid.geometry.columnX(v.placement.day)+view.grid.geometry.columnWidth-4+0.5})
        try checks.check(name+" controls named for VoiceOver",[view.previous,view.next,view.today].allSatisfy{!($0.accessibilityLabel() ?? "").isEmpty} && views.allSatisfy{!($0.accessibilityLabel() ?? "").isEmpty})
        try checks.check(name+" review docked by default only in a normal Semana",(view.review.map{!$0.isHidden} ?? false)==(mode == .week && sizeName=="normal"))
        if mode == .week{
            try checks.check(name+" week has no routines",!views.contains{$0.item.kind == .routine})
        }
        if mode == .week && sizeName=="normal"{
            view.reviewToggle.performClick(nil);try snapshot(view,root.appendingPathComponent(name+"-no-review.png"));view.reviewToggle.performClick(nil)
            view.review!.period.buttons[1].performClick(nil);try snapshot(view.review!,root.appendingPathComponent(name+"-review-month.png"))
        }
        if mode == .week && sizeName=="compact"{
            // Opened by hand: the panel docks and the seven columns get narrow; record what no longer fits.
            view.reviewToggle.performClick(nil);try snapshot(view,root.appendingPathComponent(name+"-review.png"))
            try checks.check(name+" review opens on demand",view.review?.isHidden==false && view.scroll.frame.maxX<=view.review!.frame.minX)
            view.layoutSubtreeIfNeeded();view.review!.layoutSubtreeIfNeeded()
            let valueFont=NSFont.monospacedDigitSystemFont(ofSize:13,weight:.medium)
            try checks.check(name+"-review panel figures are never cut",view.review!.rows.allSatisfy{PlannerText.width($0.value.stringValue,valueFont)<=$0.value.frame.width})
            let header=view.header,columns=header.columns!
            let headerFont=PlannerDayHeader.todayFont
            let shown=zip(header.titles(),columns.days).map{header.shown($0,day:$1,font:headerFont)}
            try checks.check(name+"-review day headers fit whole and keep the day number \(shown)",zip(shown,columns.days).allSatisfy{t,d in
                PlannerText.width(t,headerFont)<=columns.columnWidth-16 && t.hasSuffix(String(utc.component(.day,from:d)))})
        }
        if mode == .day && sizeName=="normal"{
            let grid=view.grid
            grid.mouseDown(with:mouse(.leftMouseDown,grid,NSPoint(x:grid.geometry.columnX(0)+300,y:grid.geometry.y(hour:16))))
            grid.mouseDragged(with:mouse(.leftMouseDragged,grid,NSPoint(x:grid.geometry.columnX(0)+300,y:grid.geometry.y(hour:16.25))))
            try snapshot(view,root.appendingPathComponent(name+"-drafts.png"))
            grid.mouseUp(with:mouse(.leftMouseUp,grid,NSPoint(x:grid.geometry.columnX(0)+300,y:grid.geometry.y(hour:16.25))))
        }
        try checks.check(name+" hidden",!window.isVisible && !NSApp.isActive)
    }}
    // Two simultaneous blocks cascaded in a narrow Semana: each ▶ sits where its own block shows and starts that block.
    let first=PlannerItem(id:"first",kind:.block,title:"Primero",start:at(9),end:at(10),depth:.deep,editable:true)
    let second=PlannerItem(id:"second",kind:.block,title:"Segundo",start:at(9),end:at(10),depth:.shallow,editable:true)
    let view=PlannerView(state:state(.week,items:[first,second]));view.frame=NSRect(x:0,y:0,width:640,height:520)
    let window=host(view);view.scroll(toHour:7)
    var started:[String]=[];view.onStart={started.append($0)}
    let grid=view.grid,a=grid.itemViews["first"]!,b=grid.itemViews["second"]!
    func press(_ item:PlannerItemView)->PlannerStartButton?{
        let center=item.convert(NSPoint(x:item.play!.frame.midX,y:item.play!.frame.midY),to:grid)
        grid.hover(at:center)
        let hit=window.contentView!.hitTest(grid.convert(center,to:nil)) as? PlannerStartButton
        hit?.performClick(nil);return hit
    }
    let firstHit=press(a)
    try snapshot(view,root.appendingPathComponent("light-compact-week-cascade-play.png"))
    try checks.check("cascaded simultaneous blocks: each ▶ starts its own block",a.placement.cascaded && b.placement.lane>a.placement.lane &&
        firstHit===a.play && !a.play!.isHidden && b.play!.isHidden && press(b)===b.play && started==["first","second"])
    // Text that never breaks inside a word nor is cut at mid-height: a long word in a narrow Semana, a short Google event
    // (its hours only, or nothing) and the range title at a narrow width, in light and dark.
    let narrowItems=[PlannerItem(id:"vuln",kind:.block,title:"Vulnerabilidades de seguridad web",start:at(9),end:at(11),depth:.deep,editable:true,source:"Notion"),
        PlannerItem(id:"standup",kind:.event,title:"Standup",start:at(9.5,day:1),end:at(9.75,day:1),account:"Trabajo"),
        PlannerItem(id:"cascade",kind:.event,title:"Entrevista",start:at(10,day:2),end:at(11,day:2),account:"Trabajo"),
        PlannerItem(id:"cascaded",kind:.block,title:"Documentación técnica",start:at(10.25,day:2),end:at(11.5,day:2),depth:.shallow,editable:true),
        PlannerItem(id:"sync",kind:.event,title:"Sincronización semanal",start:at(12),end:at(13),account:"Trabajo"),
        PlannerItem(id:"brief",kind:.event,title:"Revisión",start:at(14),end:at(14.5),account:"Trabajo")]
    for dark in [false,true]{
        let suffix=dark ? "-dark":""
        let view=PlannerView(state:state(.week,items:narrowItems,risk:nil));view.frame=NSRect(x:0,y:0,width:640,height:520)
        let window=host(view,dark:dark);view.scroll(toHour:8.5)
        try snapshot(view,root.appendingPathComponent("fit-narrow-week\(suffix).png"))
        let grid=view.grid,vuln=grid.itemViews["vuln"]!
        let lines=PlannerText.wrap("Vulnerabilidades de seguridad web",width:vuln.textWidth,font:PlannerText.titleFont)
        try checks.check("fit\(suffix): the long word is cut with «…», never split \(lines)",lines[0].hasPrefix("Vul") && lines[0].hasSuffix("…") &&
            lines.dropFirst().allSatisfy{!$0.hasPrefix("abili") && !$0.hasPrefix("…")})
        try checks.check("fit\(suffix): Google events say only their hours",PlannerText.sub(grid.itemViews["standup"]!.item,now:now,calendar:utc).text=="9:30 – 9:45")
        window.close()
        let day=PlannerView(state:state(.day,items:narrowItems,risk:nil));day.frame=NSRect(x:0,y:0,width:440,height:420)
        let dayWindow=host(day,dark:dark);day.scroll(toHour:8.5)
        try snapshot(day,root.appendingPathComponent("fit-narrow-header\(suffix).png"))
        try checks.check("fit\(suffix): a narrow bar shows a shorter title, whole (\(day.rangeLabel.stringValue))",day.rangeLabel.stringValue != day.rangeTitle &&
            day.rangeTitles.contains(day.rangeLabel.stringValue) && PlannerText.width(day.rangeLabel.stringValue,day.rangeLabel.font!)<=day.rangeLabel.frame.width)
        dayWindow.close()
    }
}

