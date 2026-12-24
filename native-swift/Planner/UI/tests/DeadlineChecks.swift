import AppKit
@testable import PlannerUI

/// Deadline flags under the day titles: where they sit, what they say, how they fit narrow columns, that they are
/// read-only and let the grid be used around them, and how they look in both themes.
func deadlineChecks(_ root:URL,_ checks:Checks)throws{
    let risky=PlannerDeadlineFlag(id:"risk",day:at(0),title:"Práctica 4 · Obra de teatro",source:"Todoist",atRisk:true)
    let calm=PlannerDeadlineFlag(id:"calm",day:at(0,day:2),title:"Revisión de gastos",source:"Todoist")
    let second=PlannerDeadlineFlag(id:"second",day:at(0,day:2),title:"Declaración trimestral",source:"Todoist")
    for dark in [true]{for mode in [PlannerMode.threeDays,.day,.week]{
        var s=state(mode);s.deadlineFlags=[risky,calm,second]
        let view=PlannerView(state:s);view.frame=NSRect(x:0,y:0,width:mode == .week ? 640:960,height:600)
        let window=host(view,dark:dark);view.scroll(toHour:8)
        let name="deadlines-\(dark ? "dark":"light")-\(mode == .day ? "day":mode == .threeDays ? "3days":"week")"
        try snapshot(view,root.appendingPathComponent(name+".png"))
        let flags=view.deadlines.flags,columns=view.grid.geometry
        // Asked as AppKit does when the pointer rests, with everything made while drawing already gone.
        let helps=flags.map{helpTag(view.deadlines,at:$0.rect)}
        try checks.check("each day's help tag lists all that is due (\(mode))",
            helps==flags.map{$0.all.map{"Vence: "+PlannerDeadlineFlags.describe($0)}.joined(separator:"\n")} && !helps.contains(""))
        let visible=PlannerGeometry.days(mode:mode,anchor:at(0),calendar:utc)
        try checks.check(name+" one flag per visible day with a deadline",flags.count==Set([risky,calm,second].map(\.day)).intersection(visible).count)
        try checks.check(name+" flags sit right under the day titles, inside their column",view.deadlines.frame.minY==view.header.frame.maxY
            && flags.allSatisfy{f in let i=columns.days.firstIndex(of:f.first.day)!
                return f.rect.minX>=columns.columnX(i) && f.rect.maxX<=columns.columnX(i)+columns.columnWidth && f.rect.minY>=4 && f.rect.height==PlannerDeadlineFlags.height})
        if let busy=flags.first(where:{$0.all.count==2}){
            try checks.check(name+" an at-risk deadline leads, then by title; the rest count as +N",busy.first==second
                && PlannerDeadlineFlags.order(risky,second) && !PlannerDeadlineFlags.order(second,risky))
            let shown=PlannerDeadlineFlags.pieces(busy.first,count:2,room:busy.rect.width-16)
            try checks.check(name+" the flag keeps a title and «+1» \(shown)",!shown.title.isEmpty && shown.more=="  +1")
            var chosen:[String]=[]
            view.onOpenTask={chosen.append($0)}
            let menu=view.deadlines.menu(for:busy)
            (menu.items.last as? PlannerMenuItem)?.run()
            try checks.check(name+" every grouped task has its own action",menu.items.count==2 && chosen==[calm.id]
                && view.deadlines.accessibilityCustomActions()?.count==flags.flatMap(\.all).count)
            if mode != .week{try checks.check(name+" wide columns say «· vence · Todoist»",shown.suffix==" · vence · Todoist")}
        }
        if let first=flags.first{
            let inside=view.deadlines.convert(NSPoint(x:first.rect.midX,y:first.rect.midY),to:view)
            let beside=view.deadlines.convert(NSPoint(x:first.rect.maxX+4,y:first.rect.midY),to:view)
            try checks.check(name+" the strip leaves the full scroll area free",
                view.deadlines.hitTest(inside)===view.deadlines && view.deadlines.hitTest(beside)==nil && view.deadlines.frame.maxY <= view.scroll.frame.minY)
        }
        let label=view.deadlines.accessibilityLabel() ?? ""
        try checks.check(name+" VoiceOver reads every visible deadline and which is at risk",
            label.contains("Práctica 4 · Obra de teatro, vence, Todoist, en riesgo")
            && label.contains("Revisión de gastos, vence, Todoist")==visible.contains(calm.day))
        try checks.check(name+" hidden",!window.isVisible && !NSApp.isActive)
    }}
    // Two independent targets, even when the first event starts at the top of the viewport.
    for dark in [true] {
        let top=PlannerItem(id:"top",kind:.block,title:"Bloque arriba",start:at(8),end:at(9),depth:.deep,editable:true)
        var s=state(.day,items:[top]);s.deadlineFlags=[risky]
        let view=PlannerView(state:s);view.frame=NSRect(x:0,y:0,width:960,height:600)
        let window=host(view,dark:dark);view.scroll(toHour:8)
        view.layoutSubtreeIfNeeded()
        var opened:[String]=[]
        view.onOpenTask={opened.append($0)}
        let flag=view.deadlines.flags[0].rect,point=NSPoint(x:flag.midX,y:flag.midY)
        let block=view.grid.itemViews["top"]!.frame
        try checks.check("deadline never masks the first event",!block.intersects(view.deadlines.convert(flag,to:view.grid)))
        view.deadlines.mouseDown(with:mouse(.leftMouseDown,view.deadlines,point))
        try checks.check("click opens the exact deadline without selecting a block",opened==[risky.id] && view.grid.selectedID==nil)
        let middle=NSPoint(x:block.midX,y:block.midY)
        view.grid.mouseDown(with:mouse(.leftMouseDown,view.grid,middle))
        view.grid.mouseUp(with:mouse(.leftMouseUp,view.grid,middle))
        try checks.check("the first block is still selectable separately",view.grid.selectedID=="top" && opened==[risky.id] && !window.isVisible)
        s.deadlineFlags=[]
        view.update(s);view.layoutSubtreeIfNeeded()
        try checks.check("space returns to the calendar after the last deadline disappears",view.scroll.frame.minY==view.header.frame.maxY)
    }
    // No deadline in range: no flag, nothing over the grid.
    let empty=PlannerView(state:state(.threeDays));empty.frame=NSRect(x:0,y:0,width:960,height:600);_=host(empty)
    try checks.check("without deadlines nothing is drawn or takes the pointer",empty.deadlines.flags.isEmpty
        && empty.deadlines.hitTest(NSPoint(x:200,y:empty.deadlines.frame.midY))==nil)
}
