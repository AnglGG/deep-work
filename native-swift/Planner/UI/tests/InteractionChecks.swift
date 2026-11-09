import AppKit
@testable import PlannerUI

func interactionChecks(_ checks:Checks)throws{
    let view=PlannerView(state:state(.day));view.frame=NSRect(x:0,y:0,width:900,height:640)
    let window=host(view)
    var ranges:[(PlannerMode,Date)]=[],started:[String]=[],toggled:[String]=[],created:[(Date,Date)]=[]
    var titles:[(String,Bool)]=[],dropped:[(String,Date)]=[],changed:[(String,Date,Date)]=[],replans=0,asked:[String]=[]
    view.onRangeChange={ranges.append(($0,$1))};view.onStart={started.append($0)}
    view.onToggleRoutine={toggled.append($0)};view.onCreateBlock={created.append(($0,$1));titles.append(($2,$3))};view.onDropTask={dropped.append(($0,$1))}
    view.onChangeBlock={changed.append(($0,$1,$2))};view.onReplan={replans+=1};view.onAskHistory={asked.append($0)}
    let grid=view.grid
    func center(_ id:String)->NSPoint{let f=grid.itemViews[id]!.frame;return NSPoint(x:f.midX,y:f.minY+min(20,f.height/2))}
    func point(hour:Double,day:Int=0)->NSPoint{NSPoint(x:grid.geometry.columnX(day)+grid.geometry.columnWidth*0.9,y:grid.geometry.y(hour:hour))}

    // ▶ on hover.
    let block=grid.itemViews["sem"]!
    try checks.check("▶ hidden until hover",block.play!.isHidden)
    grid.mouseMoved(with:mouse(.mouseMoved,grid,center("sem")))
    try checks.check("▶ appears on hover",!block.play!.isHidden && grid.itemViews["paper"]!.play!.isHidden)
    block.play!.performClick(nil)
    try checks.check("▶ starts the block",started==["sem"])
    var activeState=view.state;activeState.items[0].active=true;view.update(activeState)
    grid.mouseMoved(with:mouse(.mouseMoved,grid,center("paper")));grid.mouseMoved(with:mouse(.mouseMoved,grid,center("sem")))
    try checks.check("the active block shows no ▶",grid.itemViews["sem"]!.play!.isHidden && grid.itemViews["sem"]!.accessibilityCustomActions()?.isEmpty==true)
    activeState.items[0].active=false;view.update(activeState)
    grid.mouseMoved(with:mouse(.mouseMoved,grid,center("tutor")))
    try checks.check("events get no ▶",block.play!.isHidden && grid.itemViews["tutor"]!.play==nil)
    try checks.check("▶ «Empezar» and check keep 24 px hit areas",block.play!.frame.width>=60 && block.play!.frame.height>=24 && grid.itemViews["gym"]!.check!.frame.size==NSSize(width:24,height:24))
    try checks.check("VoiceOver actions for blocks",block.accessibilityCustomActions()?.map(\.name)==["Empezar"] && block.accessibilityPerformPress() && started==["sem","sem"])
    try checks.check("tooltip keeps the whole title",block.toolTip?.hasPrefix("Estudiar SEM · ejercicios del tema 4") == true)

    grid.itemViews["gym"]!.check!.performClick(nil)
    try checks.check("routine check toggles",toggled==["gym"])

    // Create: double click on a free slot, or drag across free time.
    grid.mouseDown(with:mouse(.leftMouseDown,grid,point(hour:13.6),clicks:2));grid.mouseUp(with:mouse(.leftMouseUp,grid,point(hour:13.6),clicks:2))
    try checks.check("double click opens a one-hour draft that waits for its title",created.isEmpty && grid.draft?.start==at(13.5) && grid.draft?.end==at(14.5) && !grid.draftField.isHidden && !grid.draftHint.isHidden)
    grid.draftTitle="Llamar a mamá";grid.commitDraft(more:false)
    try checks.check("↵ creates it with the typed title",created.count==1 && created[0].0==at(13.5) && created[0].1==at(14.5) && titles[0]==("Llamar a mamá",false) && grid.draft==nil)
    grid.mouseDown(with:mouse(.leftMouseDown,grid,point(hour:13.25)))
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,point(hour:14.7)))
    try checks.check("drag shows a draft",{if case .create? = grid.gesture{return true};return false}())
    grid.mouseUp(with:mouse(.leftMouseUp,grid,point(hour:14.7)))
    try checks.check("drag drafts start and end",grid.draft?.start==at(13.25) && grid.draft?.end==at(14.75))
    grid.commitDraft(more:false)
    try checks.check("an empty title creates nothing",created.count==1 && grid.draft==nil)
    grid.mouseDown(with:mouse(.leftMouseDown,grid,point(hour:13.25)))
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,point(hour:14.7)));grid.mouseUp(with:mouse(.leftMouseUp,grid,point(hour:14.7)))
    grid.commitDraft(more:true)
    try checks.check("⌘↵ asks for the full editor even untitled",created.count==2 && created[1].0==at(13.25) && created[1].1==at(14.75) && titles[1]==("",true))
    grid.mouseDown(with:mouse(.leftMouseDown,grid,point(hour:16.1),clicks:2));grid.mouseUp(with:mouse(.leftMouseUp,grid,point(hour:16.1),clicks:2))
    grid.cancel()
    try checks.check("esc drops the draft",grid.draft==nil && grid.draftField.isHidden && created.count==2)
    grid.mouseDown(with:mouse(.leftMouseDown,grid,point(hour:14)));grid.mouseUp(with:mouse(.leftMouseUp,grid,point(hour:14)))
    try checks.check("a single click creates nothing",created.count==2)

    // Move and resize own blocks; foreign events stay read-only.
    let designFrame=grid.itemViews["design"]!.frame
    grid.mouseDown(with:mouse(.leftMouseDown,grid,NSPoint(x:designFrame.midX,y:designFrame.minY+20)))
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,NSPoint(x:designFrame.midX,y:designFrame.minY+20+60)))
    try checks.check("moving shows the block at once",abs(grid.itemViews["design"]!.frame.minY-(designFrame.minY+60))<0.5)
    grid.mouseUp(with:mouse(.leftMouseUp,grid,NSPoint(x:designFrame.midX,y:designFrame.minY+20+60)))
    try checks.check("move reports new start and end",changed.count==1 && changed[0].0=="design" && changed[0].1==at(19) && changed[0].2==at(20.5))
    // Now beside «Meditar»: it shares the hour in its own column.
    let moved=grid.itemViews["design"]!.frame,bottom=moved.maxY-2
    try checks.check("moved block makes room beside a routine",moved.width<designFrame.width && !moved.intersects(grid.itemViews["meditate"]!.frame))
    grid.mouseDown(with:mouse(.leftMouseDown,grid,NSPoint(x:moved.midX,y:bottom)))
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,NSPoint(x:moved.midX,y:bottom+30)))
    grid.mouseUp(with:mouse(.leftMouseUp,grid,NSPoint(x:moved.midX,y:bottom+30)))
    try checks.check("resize from the bottom edge",changed.count==2 && changed[1].1==at(19) && changed[1].2==at(21))
    let grown=grid.itemViews["design"]!.frame,top=grown.minY+2
    try checks.check("both edges of an own block offer resizing",grid.edge(at:NSPoint(x:grown.midX,y:top))==true
        && grid.edge(at:NSPoint(x:grown.midX,y:grown.maxY-2))==false && grid.edge(at:NSPoint(x:grown.midX,y:grown.midY))==nil)
    grid.mouseDown(with:mouse(.leftMouseDown,grid,NSPoint(x:grown.midX,y:top)))
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,NSPoint(x:grown.midX,y:top-30)))
    try checks.check("resizing from the top shows the new start at once",grid.itemViews["design"]!.frame.minY<grown.minY-20
        && abs(grid.itemViews["design"]!.frame.maxY-grown.maxY)<0.5)
    grid.mouseUp(with:mouse(.leftMouseUp,grid,NSPoint(x:grown.midX,y:top-30)))
    try checks.check("resize from the top edge moves only the start",changed.count==3 && changed[2].1==at(18.5) && changed[2].2==at(21))
    var odd=view.state;odd.items[odd.items.firstIndex{$0.id=="design"}!].end=at(21+10.0/60);view.update(odd)
    let oddFrame=grid.itemViews["design"]!.frame
    grid.mouseDown(with:mouse(.leftMouseDown,grid,NSPoint(x:oddFrame.midX,y:oddFrame.minY+2)))
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,NSPoint(x:oddFrame.midX,y:oddFrame.maxY)))
    grid.mouseUp(with:mouse(.leftMouseUp,grid,NSPoint(x:oddFrame.midX,y:oddFrame.maxY)))
    try checks.check("a top edge dragged past the end stops on the grid and keeps the end's minutes",changed.count==4
        && changed[3].1==at(20.75) && changed[3].2==at(21+10.0/60))
    grid.mouseDown(with:mouse(.leftMouseDown,grid,center("tutor")))
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,NSPoint(x:center("tutor").x,y:center("tutor").y+120)))
    grid.mouseUp(with:mouse(.leftMouseUp,grid,NSPoint(x:center("tutor").x,y:center("tutor").y+120)))
    try checks.check("foreign event is read-only",changed.count==4 && grid.itemViews["tutor"]!.frame.minY==grid.geometry.y(hour:15)+1)
    grid.mouseDown(with:mouse(.leftMouseDown,grid,center("proposal")))
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,NSPoint(x:center("proposal").x,y:center("proposal").y+120)))
    grid.mouseUp(with:mouse(.leftMouseUp,grid,NSPoint(x:center("proposal").x,y:center("proposal").y+120)))
    try checks.check("proposals and sessions are not dragged",changed.count==4)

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
    try checks.check("› moves one day",ranges.last!.0 == .day && ranges.last!.1==at(0,day:1) && view.rangeTitle=="Martes, 10 de noviembre" && view.rangeLabel.stringValue==view.rangeTitle)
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
    // The window bar drives the range: the view's own toolbar and risk notice step aside.
    let bare=PlannerView(state:state(.threeDays));bare.showsToolbar=false;bare.frame=NSRect(x:0,y:0,width:900,height:1000)
    let bareWindow=host(bare)
    try checks.check("without its toolbar the header starts at the top",bare.header.frame.minY==0 && bare.header.frame.height==41 && bare.modes.isHidden && bare.risk.isHidden)
    try checks.check("the 24 h grid scrolls inside the room, the legend follows it",bare.grid.frame.height>bare.scroll.frame.height && bare.legend.frame.maxY==bare.bounds.height && bare.legend.frame.minY==bare.scroll.frame.maxY && !bare.legend.isHidden)
    try checks.check("today opens scrolled to four hours before now",abs(bare.scroll.contentView.bounds.minY-(bare.grid.geometry.y(hour:9)-PlannerGeometry.topPadding))<1)
    bare.step(1);bare.step(1)
    try checks.check("future days show no legend",bare.legend.isHidden);bare.goToToday()
    try checks.check("public range controls",bare.state.anchor==at(0) && bare.rangeTitle=="Lunes, 9 de noviembre")
    bare.select(.week);try checks.check("public selector",bare.state.mode == .week && bare.rangeTitle=="9 – 15 de noviembre")
    try checks.check("hidden fixture",!bareWindow.isVisible)
    try checks.check("hidden fixture",!window.isVisible && !NSApp.isActive)
}
