import AppKit
@testable import PlannerUI

/// Deadline flags under the day titles: where they sit, what they say, how they fit narrow columns, that they are
/// read-only and let the grid be used around them, and how they look in both themes.
func deadlineChecks(_ root:URL,_ checks:Checks)throws{
    let risky=PlannerDeadlineFlag(day:at(0),title:"Práctica 4 · Bases de datos",source:"Todoist",atRisk:true)
    let calm=PlannerDeadlineFlag(day:at(0,day:2),title:"Revisión de gastos",source:"Todoist")
    let second=PlannerDeadlineFlag(day:at(0,day:2),title:"Declaración trimestral",source:"Todoist")
    for dark in [false,true]{for mode in [PlannerMode.threeDays,.day,.week]{
        var s=state(mode,risk:nil);s.deadlineFlags=[risky,calm,second]
        let view=PlannerView(state:s);view.frame=NSRect(x:0,y:0,width:mode == .week ? 640:960,height:600)
        let window=host(view,dark:dark);view.scroll(toHour:8)
        let name="deadlines-\(dark ? "dark":"light")-\(mode == .day ? "day":mode == .threeDays ? "3days":"week")"
        try snapshot(view,root.appendingPathComponent(name+".png"))
        let flags=view.deadlines.flags,columns=view.grid.geometry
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
            if mode != .week{try checks.check(name+" wide columns say «· vence · Todoist»",shown.suffix==" · vence · Todoist")}
        }
        if let first=flags.first{
            let inside=view.deadlines.convert(NSPoint(x:first.rect.midX,y:first.rect.midY),to:view)
            let beside=view.deadlines.convert(NSPoint(x:first.rect.maxX+4,y:first.rect.midY),to:view)
            try checks.check(name+" only the flags take the pointer; the grid beside them stays usable",
                view.deadlines.hitTest(inside)===view.deadlines && view.deadlines.hitTest(beside)==nil && view.deadlines.target===view.grid)
        }
        let label=view.deadlines.accessibilityLabel() ?? ""
        try checks.check(name+" VoiceOver reads every visible deadline and which is at risk",
            label.contains("Práctica 4 · Bases de datos, vence, Todoist, en riesgo")
            && label.contains("Revisión de gastos, vence, Todoist")==visible.contains(calm.day))
        try checks.check(name+" hidden",!window.isVisible && !NSApp.isActive)
    }}
    // A block under a flag stays selectable: the click on the flag reaches the grid.
    do{
        let top=PlannerItem(id:"top",kind:.block,title:"Bloque arriba",start:at(8),end:at(9),depth:.deep,editable:true)
        var s=state(.day,items:[top],risk:nil);s.deadlineFlags=[risky]
        let view=PlannerView(state:s);view.frame=NSRect(x:0,y:0,width:960,height:600);let window=host(view);view.scroll(toHour:8)
        view.layoutSubtreeIfNeeded()
        let flag=view.deadlines.flags[0].rect,point=view.deadlines.convert(NSPoint(x:flag.midX,y:flag.midY),to:nil)
        let gridPoint=view.grid.convert(point,from:nil)
        try checks.check("the block sits under the flag",view.grid.itemViews["top"]!.frame.contains(gridPoint))
        view.deadlines.mouseDown(with:NSEvent.mouseEvent(with:.leftMouseDown,location:point,modifierFlags:[],timestamp:0,windowNumber:window.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!)
        view.deadlines.mouseUp(with:NSEvent.mouseEvent(with:.leftMouseUp,location:point,modifierFlags:[],timestamp:0,windowNumber:window.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:0)!)
        try checks.check("a click on a flag selects the block under it",view.grid.selectedID=="top")
    }
    // No deadline in range: no flag, nothing over the grid.
    let empty=PlannerView(state:state(.threeDays,risk:nil));empty.frame=NSRect(x:0,y:0,width:960,height:600);_=host(empty)
    try checks.check("without deadlines nothing is drawn or takes the pointer",empty.deadlines.flags.isEmpty
        && empty.deadlines.hitTest(NSPoint(x:200,y:empty.deadlines.frame.midY))==nil)
}
