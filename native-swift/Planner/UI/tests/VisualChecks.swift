import AppKit
@testable import PlannerUI

/// Día, 3 días and Semana, normal and compact, with blocks, events and sessions.
func visualChecks(_ root:URL,_ checks:Checks)throws{
    let sizes:[(String,NSSize)]=[("normal",NSSize(width:960,height:700)),("compact",NSSize(width:640,height:520))]
    for (sizeName,size) in sizes{for mode in PlannerMode.allCases{
        let view=PlannerView(state:state(mode));view.frame=NSRect(origin:.zero,size:size)
        let window=host(view)
        let name="\(sizeName)-\(mode == .day ? "day":mode == .threeDays ? "3days":"week")"
        try snapshot(view,root.appendingPathComponent(name+".png"))
        let views=Array(view.grid.itemViews.values),geometry=view.grid.geometry
        try checks.check(name+" items overlap only as a cascade",views.allSatisfy{a in views.allSatisfy{b in a===b || !a.frame.insetBy(dx:0.5,dy:0.5).intersects(b.frame.insetBy(dx:0.5,dy:0.5)) ||
            (a.placement.cascaded && b.placement.cascaded && a.placement.lane != b.placement.lane)}})
        try checks.check(name+" items stay inside their day column",views.allSatisfy{v in let span=geometry.itemSpan(v.placement.day);return v.frame.minX>=span.x-0.5 && v.frame.maxX<=span.x+span.width+0.5})
        try checks.check(name+" every item is named for VoiceOver, hidden window",views.allSatisfy{!($0.accessibilityLabel() ?? "").isEmpty} && !window.isVisible && !NSApp.isActive)
        window.close()
    }}
    // Two simultaneous blocks cascaded in a narrow Semana: each ▶ sits where its own block shows and starts that block.
    let first=PlannerItem(id:"first",kind:.block,title:"Primero",start:at(14),end:at(15),depth:.deep,editable:true)
    let second=PlannerItem(id:"second",kind:.block,title:"Segundo",start:at(14),end:at(15),depth:.shallow,editable:true)
    let view=PlannerView(state:state(.week,items:[first,second]));view.frame=NSRect(x:0,y:0,width:640,height:520)
    let window=host(view);view.scroll(toHour:13)
    var started:[String]=[];view.onStart={started.append($0)}
    let grid=view.grid,a=grid.itemViews["first"]!,b=grid.itemViews["second"]!
    func press(_ item:PlannerItemView)->PlannerStartButton?{
        grid.hover(id:item.item.id)
        let center=item.convert(NSPoint(x:item.play!.frame.midX,y:item.play!.frame.midY),to:grid)
        grid.hover(at:center)
        let hit=window.contentView!.hitTest(grid.convert(center,to:nil)) as? PlannerStartButton
        hit?.performClick(nil);return hit
    }
    let firstHit=press(a)
    try snapshot(view,root.appendingPathComponent("compact-week-cascade-play.png"))
    try checks.check("cascaded simultaneous blocks: each ▶ starts its own block",a.placement.cascaded && b.placement.lane>a.placement.lane &&
        firstHit===a.play && !a.play!.isHidden && b.play!.isHidden && press(b)===b.play && started==["first","second"])
    // Text that never breaks inside a word nor is cut at mid-height: a long word in a narrow Semana, a short Google event
    // (its hours only, or nothing) and the range title at a narrow width, in light and dark.
    let narrowItems=[PlannerItem(id:"vuln",kind:.block,title:"Interpretaciones de canciones hoy",start:at(9),end:at(11),depth:.deep,editable:true,source:"Notion"),
        PlannerItem(id:"standup",kind:.event,title:"Standup",start:at(9.5,day:1),end:at(9.75,day:1),account:"Trabajo"),
        PlannerItem(id:"cascade",kind:.event,title:"Entrevista",start:at(10,day:2),end:at(11,day:2),account:"Trabajo"),
        PlannerItem(id:"cascaded",kind:.block,title:"Documentación técnica",start:at(10.25,day:2),end:at(11.5,day:2),depth:.shallow,editable:true),
        PlannerItem(id:"sync",kind:.event,title:"Sincronización semanal",start:at(12),end:at(13),account:"Trabajo"),
        PlannerItem(id:"brief",kind:.event,title:"Revisión",start:at(14),end:at(14.5),account:"Trabajo")]
    for dark in [true]{
        let suffix=dark ? "-dark":""
        let view=PlannerView(state:state(.week,items:narrowItems));view.frame=NSRect(x:0,y:0,width:640,height:520)
        let window=host(view,dark:dark);view.scroll(toHour:8.5)
        try snapshot(view,root.appendingPathComponent("fit-narrow-week\(suffix).png"))
        let grid=view.grid,vuln=grid.itemViews["vuln"]!
        let lines=PlannerText.wrap("Interpretaciones de canciones hoy",width:vuln.textWidth,font:vuln.titleFont)
        try checks.check("fit\(suffix): the long word is cut with «…», never split \(lines)",lines[0].hasPrefix("Int") && lines[0].hasSuffix("…") &&
            lines.dropFirst().allSatisfy{!$0.hasPrefix("abili") && !$0.hasPrefix("…")})
        try checks.check("fit\(suffix): Google events say only their hours",PlannerText.sub(grid.itemViews["standup"]!.item,now:now,calendar:utc).text=="9:30 – 9:45")
        window.close()
    }
}

