import AppKit
@testable import PlannerUI

func interactionChecks(_ checks:Checks)throws{
    let view=PlannerView(state:state(.day));view.frame=NSRect(x:0,y:0,width:900,height:640)
    let window=host(view)
    var ranges:[(PlannerMode,Date)]=[],started:[String]=[],opened:[String]=[],toggled:[String]=[],created:[(Date,Date)]=[]
    var dropped:[(String,Date)]=[],changed:[(String,Date,Date)]=[],replans=0,asked:[String]=[]
    view.onRangeChange={ranges.append(($0,$1))};view.onStart={started.append($0)};view.onOpenSession={opened.append($0)}
    view.onToggleRoutine={toggled.append($0)};view.onCreateBlock={created.append(($0,$1))};view.onDropTask={dropped.append(($0,$1))}
    view.onChangeBlock={changed.append(($0,$1,$2))};view.onReplan={replans+=1};view.onAskHistory={asked.append($0)}
    let grid=view.grid
    func center(_ id:String)->NSPoint{let f=grid.itemViews[id]!.frame;return NSPoint(x:f.midX,y:f.minY+min(20,f.height/2))}
    func point(hour:Double,day:Int=0)->NSPoint{NSPoint(x:grid.geometry.columnX(day)+grid.geometry.columnWidth*0.9,y:CGFloat(hour)*48)}

    // ▶ on hover; ⌥ opens the session panel.
    let block=grid.itemViews["sem"]!
    try checks.check("▶ hidden until hover",block.play!.isHidden)
    grid.mouseMoved(with:mouse(.mouseMoved,grid,center("sem")))
    try checks.check("▶ appears on hover",!block.play!.isHidden && grid.itemViews["paper"]!.play!.isHidden)
    block.play!.performClick(nil);block.play!.handler([.option])
    try checks.check("▶ starts, ⌥ opens the session panel",started==["sem"] && opened==["sem"])
    grid.mouseMoved(with:mouse(.mouseMoved,grid,center("tutor")))
    try checks.check("events get no ▶",block.play!.isHidden && grid.itemViews["tutor"]!.play==nil)
    try checks.check("▶ and check keep 24 px hit areas",block.play!.frame.width>=24 && block.play!.frame.height>=24 && grid.itemViews["gym"]!.check!.frame.size==NSSize(width:24,height:24))
    try checks.check("VoiceOver actions for blocks",block.accessibilityCustomActions()?.map(\.name)==["Empezar","Abrir panel de sesión"] && block.accessibilityPerformPress() && started==["sem","sem"])
    try checks.check("tooltip keeps the whole title",block.toolTip?.hasPrefix("Estudiar SEM · ejercicios del tema 4 · 1 h 40 de 2 h · iPhone 15 min") == true)

    grid.itemViews["gym"]!.check!.performClick(nil)
    try checks.check("routine check toggles",toggled==["gym"])

    // Create: double click on a free slot, or drag across free time.
    grid.mouseDown(with:mouse(.leftMouseDown,grid,point(hour:21.6),clicks:2));grid.mouseUp(with:mouse(.leftMouseUp,grid,point(hour:21.6),clicks:2))
    try checks.check("double click creates one hour from the slot",created.count==1 && created[0].0==at(21.5) && created[0].1==at(22.5))
    grid.mouseDown(with:mouse(.leftMouseDown,grid,point(hour:21)))
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,point(hour:22.2)))
    try checks.check("drag shows a draft",{if case .create? = grid.gesture{return true};return false}())
    grid.mouseUp(with:mouse(.leftMouseUp,grid,point(hour:22.2)))
    try checks.check("drag creates start and end",created.count==2 && created[1].0==at(21) && created[1].1==at(22.25))
    grid.mouseDown(with:mouse(.leftMouseDown,grid,point(hour:23)));grid.mouseUp(with:mouse(.leftMouseUp,grid,point(hour:23)))
    try checks.check("a single click creates nothing",created.count==2)

    // Move and resize own blocks; foreign events stay read-only.
    let designFrame=grid.itemViews["design"]!.frame
    grid.mouseDown(with:mouse(.leftMouseDown,grid,NSPoint(x:designFrame.midX,y:designFrame.minY+20)))
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,NSPoint(x:designFrame.midX,y:designFrame.minY+20+48)))
    try checks.check("moving shows the block at once",abs(grid.itemViews["design"]!.frame.minY-(designFrame.minY+48))<0.5)
    grid.mouseUp(with:mouse(.leftMouseUp,grid,NSPoint(x:designFrame.midX,y:designFrame.minY+20+48)))
    try checks.check("move reports new start and end",changed.count==1 && changed[0].0=="design" && changed[0].1==at(19) && changed[0].2==at(20.5))
    // Now beside «Meditar»: it shares the hour in its own column.
    let moved=grid.itemViews["design"]!.frame,bottom=moved.maxY-2
    try checks.check("moved block makes room beside a routine",moved.width<designFrame.width && !moved.intersects(grid.itemViews["meditate"]!.frame))
    grid.mouseDown(with:mouse(.leftMouseDown,grid,NSPoint(x:moved.midX,y:bottom)))
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,NSPoint(x:moved.midX,y:bottom+24)))
    grid.mouseUp(with:mouse(.leftMouseUp,grid,NSPoint(x:moved.midX,y:bottom+24)))
    try checks.check("resize from the bottom edge",changed.count==2 && changed[1].1==at(19) && changed[1].2==at(21))
    grid.mouseDown(with:mouse(.leftMouseDown,grid,center("tutor")))
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,NSPoint(x:center("tutor").x,y:center("tutor").y+96)))
    grid.mouseUp(with:mouse(.leftMouseUp,grid,NSPoint(x:center("tutor").x,y:center("tutor").y+96)))
    try checks.check("foreign event is read-only",changed.count==2 && grid.itemViews["tutor"]!.frame.minY==15*48)
    grid.mouseDown(with:mouse(.leftMouseDown,grid,center("proposal")))
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,NSPoint(x:center("proposal").x,y:center("proposal").y+96)))
    grid.mouseUp(with:mouse(.leftMouseUp,grid,NSPoint(x:center("proposal").x,y:center("proposal").y+96)))
    try checks.check("proposals and sessions are not dragged",changed.count==2)

    // Drop a task from the tasks column.
    let pasteboard=NSPasteboard(name:NSPasteboard.Name("planner-drop-\(ProcessInfo.processInfo.processIdentifier)"))
    pasteboard.clearContents();pasteboard.writeObjects([PlannerPasteboard.item(taskID:"todoist:42")])
    grid.showDrop(at:point(hour:16.1))
    try checks.check("drop indicator at the snapped time",grid.dropTime==at(16))
    try checks.check("dropped task gives its id and start",grid.acceptDrop(pasteboard,at:point(hour:16.1)) && dropped.count==1 && dropped[0].0=="todoist:42" && dropped[0].1==at(16) && grid.dropTime==nil)
    pasteboard.clearContents();pasteboard.setString("text",forType:.string)
    try checks.check("other drags are refused",!grid.acceptDrop(pasteboard,at:point(hour:16)) && dropped.count==1)
    pasteboard.releaseGlobally()

    // Range: selector, ‹ ›, «Ir a hoy».
    view.next.performClick(nil)
    try checks.check("› moves one day",ranges.last!.0 == .day && ranges.last!.1==at(0,day:1) && view.rangeTitle.stringValue=="Martes, 10 de noviembre")
    view.modes.buttons[2].performClick(nil)
    try checks.check("Semana opens the week of the anchor",ranges.last!.0 == .week && ranges.last!.1==at(0) && view.state.mode == .week)
    view.next.performClick(nil)
    try checks.check("› moves one week",ranges.last!.1==at(0,day:7))
    view.today.performClick(nil)
    try checks.check("Ir a hoy returns to this week",ranges.last!.0 == .week && ranges.last!.1==at(0))
    view.modes.buttons[1].performClick(nil)
    try checks.check("3 días start today",ranges.last!.0 == .threeDays && ranges.last!.1==at(0) && view.grid.geometry.days.count==3)
    try checks.check("selector values for VoiceOver",view.modes.buttons[1].accessibilityValue() as? String=="seleccionado")
    try checks.check("toolbar hit areas ≥ 28 px",[view.previous,view.next,view.today].allSatisfy{$0.frame.height>=28 && $0.frame.width>=28} && view.modes.buttons.allSatisfy{$0.frame.height>=24})

    // Review panel only in Semana; Mes only swaps the figures.
    try checks.check("no review outside Semana",view.review?.isHidden != false && view.reviewToggle.isHidden)
    view.modes.buttons[2].performClick(nil)
    let panel=view.review!
    try checks.check("review docked in Semana",!panel.isHidden && panel.frame.maxX==view.bounds.width && view.scroll.frame.maxX<=panel.frame.minX)
    try checks.check("week figures",panel.rows[0].value.stringValue=="12 h 30 de 15 h" && panel.rows[1].value.stringValue=="14" && panel.rows[3].value.stringValue=="5 de 7")
    let days=view.grid.geometry.days
    panel.period.buttons[1].performClick(nil)
    try checks.check("Mes swaps only the figures",panel.rows[0].value.stringValue=="41 h 15 de 60 h" && panel.rows[2].value.stringValue=="13 h 40" && view.grid.geometry.days==days && view.state.mode == .week)
    try checks.check("project rows name the origin",panel.rows[4].label.stringValue=="Todoist · Universidad")
    panel.question.stringValue="¿Cuánto dediqué a Budgy este mes?";panel.ask.performClick(nil)
    try checks.check("ask the history and clear the field",asked==["¿Cuánto dediqué a Budgy este mes?"] && panel.question.stringValue.isEmpty)
    panel.question.stringValue="   ";panel.ask.performClick(nil)
    try checks.check("blank questions are not sent",asked.count==1)
    view.reviewToggle.performClick(nil)
    try checks.check("review can be undocked",panel.isHidden && view.scroll.frame.width==view.bounds.width)
    view.reviewToggle.performClick(nil)
    view.risk.button.performClick(nil)
    try checks.check("replan from the risk notice",replans==1 && !view.risk.isHidden)
    var calm=view.state;calm.risk=nil;view.update(calm)
    try checks.check("no notice without risk",view.risk.isHidden)

    // Week layout stays well under a frame.
    var busy=state(.week);busy.items=[]
    for day in 0..<7{for i in 0..<18{
        let hour:Double=7+Double(i)*0.75,kind:PlannerItem.Kind=i%3==0 ? .event:.block
        let session:DateInterval?=i%2==0 ? span(hour,hour+1,day:day):nil
        busy.items.append(PlannerItem(id:"x\(day)-\(i)",kind:kind,title:"Bloque \(i) con un título largo",start:at(hour,day:day),end:at(hour+1.5,day:day),
            session:session,realMinutes:50,iPhoneMinutes:i%4==0 ? 12:0))
    }}
    var times:[Double]=[]
    for _ in 0..<7{let start=Date();view.update(busy);view.display();times.append(Date().timeIntervalSince(start)*1000)}
    let median=times.sorted()[3]
    checks.values.append(["name":"week layout and draw median ms","value":median,"passed":true])
    try checks.check("week of 126 items updates and draws under 16 ms (\(String(format:"%.1f",median)) ms)",median<16)
    try checks.check("hidden fixture",!window.isVisible && !NSApp.isActive)
}
