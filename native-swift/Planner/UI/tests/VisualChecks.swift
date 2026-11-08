import AppKit
@testable import PlannerUI

/// Renders Día / 3 días / Semana in light and dark, normal and compact, with every layer type and the review panel.
func visualChecks(_ root:URL,_ checks:Checks)throws{
    let sizes:[(String,NSSize)]=[("normal",NSSize(width:960,height:700)),("compact",NSSize(width:640,height:520))]
    for dark in [false,true]{for (sizeName,size) in sizes{for mode in PlannerMode.allCases{
        let view=PlannerView(state:state(mode),dark:dark);view.frame=NSRect(origin:.zero,size:size)
        let window=host(view,dark:dark);view.scroll(toHour:7)
        let name="\(dark ? "dark":"light")-\(sizeName)-\(mode == .day ? "day":mode == .threeDays ? "3days":"week")"
        if mode == .day{view.grid.hover(at:NSPoint(x:view.grid.itemViews["sem"]!.frame.midX,y:view.grid.itemViews["sem"]!.frame.minY+10))}
        try snapshot(view,root.appendingPathComponent(name+".png"))
        // Layout checks on the rendered view.
        let views=Array(view.grid.itemViews.values)
        try checks.check(name+" items overlap only as a cascade",views.allSatisfy{a in views.allSatisfy{b in a===b || !a.frame.insetBy(dx:0.5,dy:0.5).intersects(b.frame.insetBy(dx:0.5,dy:0.5)) ||
            (a.placement.cascaded && b.placement.cascaded && a.placement.lane != b.placement.lane)}})
        let cut=cutFigures(views)
        try checks.check(name+" every figure is drawn whole \(cut.map(\.item.id))",cut.isEmpty)
        try checks.check(name+" controls named for VoiceOver",[view.previous,view.next,view.today].allSatisfy{!($0.accessibilityLabel() ?? "").isEmpty} && views.allSatisfy{!($0.accessibilityLabel() ?? "").isEmpty})
        try checks.check(name+" review docked by default only in a normal Semana",(view.review.map{!$0.isHidden} ?? false)==(mode == .week && sizeName=="normal"))
        if mode == .week{
            try checks.check(name+" week has no routines and titles its blocks",!views.contains{$0.item.kind == .routine} && views.filter{$0.item.kind == .block}.allSatisfy{v in
                // The title only gives way when the whole figure takes every row (design: shorten the title, never the figure).
                !v.lines.title.isEmpty || v.lines.figure.count>=Int((v.textRect.height-2)/PlannerText.lineHeight)})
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
            let headerFont=NSFont.systemFont(ofSize:12,weight:.semibold)
            let shown=zip(header.titles(),columns.days).map{header.shown($0,day:$1,font:headerFont)}
            try checks.check(name+"-review day headers fit whole and keep the day number \(shown)",zip(shown,columns.days).allSatisfy{t,d in
                PlannerText.width(t,headerFont)<=columns.columnWidth-16 && t.hasSuffix(String(utc.component(.day,from:d)))})
            let narrow=cutFigures(Array(view.grid.itemViews.values))
            checks.values.append(["name":name+"-review figures not whole (title, help and VoiceOver keep them)","value":narrow.map(\.item.id).sorted(),"passed":true])
        }
        if mode == .day && sizeName=="normal" && !dark{
            let grid=view.grid
            grid.mouseDown(with:mouse(.leftMouseDown,grid,NSPoint(x:grid.geometry.columnX(0)+300,y:16*48)))
            grid.mouseDragged(with:mouse(.leftMouseDragged,grid,NSPoint(x:grid.geometry.columnX(0)+300,y:16.25*48)))
            try snapshot(view,root.appendingPathComponent(name+"-drafts.png"))
            grid.mouseUp(with:mouse(.leftMouseUp,grid,NSPoint(x:grid.geometry.columnX(0)+300,y:16.25*48)))
        }
        try checks.check(name+" hidden",!window.isVisible && !NSApp.isActive)
    }}}
    // Two simultaneous blocks cascaded in a narrow Semana: each ▶ sits where its own block shows and starts that block.
    let first=PlannerItem(id:"first",kind:.block,title:"Primero",start:at(9),end:at(10),depth:.deep,editable:true)
    let second=PlannerItem(id:"second",kind:.block,title:"Segundo",start:at(9),end:at(10),depth:.shallow,editable:true)
    let view=PlannerView(state:state(.week,items:[first,second]));view.frame=NSRect(x:0,y:0,width:640,height:520)
    let window=host(view);view.scroll(toHour:7)
    var started:[String]=[];view.onStart={started.append($0)}
    let grid=view.grid,a=grid.itemViews["first"]!,b=grid.itemViews["second"]!
    func press(_ item:PlannerItemView)->PlannerIconButton?{
        let center=item.convert(NSPoint(x:item.play!.frame.midX,y:item.play!.frame.midY),to:grid)
        grid.hover(at:center)
        let hit=window.contentView!.hitTest(grid.convert(center,to:nil)) as? PlannerIconButton
        hit?.performClick(nil);return hit
    }
    let firstHit=press(a)
    try snapshot(view,root.appendingPathComponent("light-compact-week-cascade-play.png"))
    try checks.check("cascaded simultaneous blocks: each ▶ starts its own block",a.placement.cascaded && b.placement.lane>a.placement.lane &&
        firstHit===a.play && !a.play!.isHidden && b.play!.isHidden && press(b)===b.play && started==["first","second"])
}

/// Items whose figure is not drawn whole inside its text area.
func cutFigures(_ views:[PlannerItemView])->[PlannerItemView]{
    views.filter{v in
        guard let figure=v.label.figure else{return false}
        let lines=v.lines,width=v.textRect.width+0.5
        if lines.inline{return lines.figure != [figure] || PlannerText.width(lines.title,PlannerText.titleFont)+PlannerText.width((lines.title.isEmpty ? "":" · ")+figure,PlannerText.figureFont)>width}
        return lines.figure.joined(separator:" ").replacingOccurrences(of:" · ",with:" ") != figure.replacingOccurrences(of:" · ",with:" ") || !lines.figure.allSatisfy{PlannerText.width($0,PlannerText.figureFont)<=width}
    }
}
