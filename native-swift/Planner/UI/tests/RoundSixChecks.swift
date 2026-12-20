import AppKit
@testable import PlannerUI

/// Round 6 of the audit: a check announces a value change to VoiceOver only when its value really flips (a search or a
/// refresh says nothing); the picker's «Hecha» carries the row's full name; closing the picker brings the card back with
/// the focus where the result is (Cancelar: «+ Añadir tarea»; Añadir: the first added row); tasks planned in another
/// block show only while searching, under «En otros bloques»; and the card's list always ends on a whole row.
/// The scene is the organizer's: one day, no toolbar, legend, risk notice or usage strip, the block on the day shown.
func roundSixChecks(_ root:URL,_ checks:Checks)throws{
    let folder=root.appendingPathComponent("ronda6",isDirectory:true)
    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    try sceneChecks(checks)
    try announceChecks(checks)
    try doneNameChecks(checks)
    try closeFocusChecks(checks)
    try elsewhereChecks(folder,checks)
    try wholeRowChecks(folder,checks)
}

/// The block of the scene: this afternoon, on the Monday the planner shows.
let sceneBlock=PlannerItem(id:"focus",kind:.block,title:"Bloque de la tarde",start:at(15),end:at(17),depth:.deep,editable:true)
/// The planner as the organizer composes it (OrganizerScreen, DesktopOrganizer): day mode, the range in the window bar
/// (no toolbar), no legend, no risk notice, no usage strip, no review.
func scenePlanner(height:CGFloat=640,dark:Bool=false,items:[PlannerItem]=[sceneBlock])->(PlannerView,NSWindow){
    let view=PlannerView(state:PlannerState(mode:.day,anchor:at(0),now:now,items:items,calendar:utc))
    view.showsToolbar=false;view.showsLegend=false
    view.frame=NSRect(x:0,y:0,width:1110,height:height)
    let window=host(view,dark:dark);view.scroll(toHour:14)
    return (view,window)
}
func sceneDetail(title:String=sceneBlock.title,tasks:[PlannerBlockTask])->PlannerBlockDetail{
    var value=PlannerBlockDetail(id:"focus",title:title,when:"Lunes, 9 de noviembre · 15:00 – 17:00",color:Theme.deep,calendar:"Google · Personal",editable:true)
    value.blockTasks=tasks;return value
}
private let free:[PlannerBlockDetail.Task]=[
    .init(id:"a",title:"Conectar pagos con Stripe",subtitle:"CutMax · Todoist",logo:nil),
    .init(id:"b",title:"Práctica 4 · Bases de datos",subtitle:"Universidad · Notion",logo:nil),
    .init(id:"c",title:"Llamar al seguro",subtitle:"Personal · Recordatorios",logo:nil),
    .init(id:"d",title:"Preparar la demo",subtitle:"",logo:nil)]
private let planned:[PlannerBlockDetail.Task]=[
    .init(id:"e",title:"Preparar el presupuesto",subtitle:"Budgy · Notion",logo:nil,elsewhere:"En «Finanzas» · Hoy 16:00"),
    .init(id:"f",title:"Preparar las diapositivas",subtitle:"Universidad · Todoist",logo:nil,elsewhere:"En «Clase» · Mañana 10:00")]

/// The scene matches production: same day for the grid, the block and its card; no control the organizer hides.
private func sceneChecks(_ checks:Checks)throws{
    let (view,window)=scenePlanner()
    view.detail={ $0=="focus" ? sceneDetail(tasks:[]):nil }
    view.showDetail("focus")
    let day=utc.component(.day,from:view.state.anchor),blockDay=utc.component(.day,from:sceneBlock.start)
    try checks.check("r6 scene: the organizer's planner (day, no toolbar, legend, risk or usage strip) and the card's day is the grid's",
        view.state.mode == .day && !view.showsToolbar && !view.showsLegend && view.state.risk==nil && !view.state.showsUsageStrip
        && !view.offersDayReview && day==9 && blockDay==9 && view.card?.detail.when.hasPrefix("Lunes, 9 de noviembre")==true
        && utc.isDate(view.state.now,inSameDayAs:sceneBlock.start) && view.state.now<sceneBlock.start)
    window.close()
}

/// A check set to the value it has announces nothing; a real flip announces once. The picker's search and refresh
/// never announce; a toggle announces only on the row that flipped.
private func announceChecks(_ checks:Checks)throws{
    let button=BlockButton("",style:.check(false))
    button.style = .check(false);button.style = .check(false)
    let same=button.valueChanges
    button.style = .check(true);button.style = .check(true)
    try checks.check("r6 announce: a check set to its own value says nothing; a flip says it once [\(same), \(button.valueChanges)]",same==0 && button.valueChanges==1)
    let (view,window)=scenePlanner()
    view.showTaskPicker("focus",choices:free+planned){_ in}
    let picker=view.taskPicker!
    func counts()->[Int]{picker.rows.flatMap{[$0.check.valueChanges,$0.done.valueChanges]}}
    picker.filter("pr");picker.filter("");picker.refresh();picker.filter("")
    try checks.check("r6 announce: searching and refreshing announce nothing [\(counts())]",counts().allSatisfy{$0==0})
    picker.rows[1].check.performClick(nil)
    try checks.check("r6 announce: a pick announces on its own row only [\(counts())]",counts()==[0,0, 1,0, 0,0, 0,0])
    picker.rows[1].done.performClick(nil)
    picker.filter("bases");picker.filter("")
    try checks.check("r6 announce: «Hecha» announces on itself only, and a search after it says nothing [\(counts())]",counts()==[0,0, 1,1, 0,0, 0,0])
    window.close()
}

/// «Hecha» is named like its row: «Marcar hecha: «título», proyecto · origen».
private func doneNameChecks(_ checks:Checks)throws{
    let (view,window)=scenePlanner()
    view.showTaskPicker("focus",choices:free+planned){_ in}
    let picker=view.taskPicker!
    picker.rows[0].check.performClick(nil)
    picker.filter("prepar")
    let byID=Dictionary(uniqueKeysWithValues:zip(picker.shown.map(\.id),picker.rows))
    picker.filter("")
    try checks.check("r6 «Hecha» name: title and project · origin, as its row",
        picker.rows[0].done.accessibilityLabel()=="Marcar hecha: «Conectar pagos con Stripe», CutMax · Todoist"
        && picker.rows[3].done.accessibilityLabel()=="Marcar hecha: «Preparar la demo»"
        && byID["e"]?.done.accessibilityLabel()=="Marcar hecha: «Preparar el presupuesto», Budgy · Notion, En «Finanzas» · Hoy 16:00"
        && picker.rows[0].done.accessibilityRole() == .checkBox && !picker.rows[0].done.isHidden)
    window.close()
}

/// Cancelar (also ✕ and esc) brings the card back with the focus on «+ Añadir tarea»; Añadir brings it back with the
/// focus on the first added row, also when the caller's state brings the rows a moment later.
private func closeFocusChecks(_ checks:Checks)throws{
    var current=sceneDetail(tasks:[PlannerBlockTask(id:"x",title:"Revisar la PR")])
    var writesNow=true
    let (view,window)=scenePlanner()
    view.detail={ $0=="focus" ? current:nil }
    view.onAddTasks={[weak view] id in
        view?.showTaskPicker(id,choices:free){picks in
            guard writesNow else {return}
            current.blockTasks+=picks.map{pick in PlannerBlockTask(id:pick.id,title:free.first{$0.id==pick.id}!.title)}
            view?.update(view!.state)
        }
    }
    view.showDetail("focus")
    func open()->PlannerTaskPicker{view.card!.addTasks.performClick(nil);return view.taskPicker!}
    var picker=open()
    try checks.check("r6 close: the picker replaces the card, the search field has the focus",view.card==nil && picker.window != nil
        && (window.firstResponder as? NSTextView).map{$0.isDescendant(of:picker.search)}==true)
    picker.cancel.performClick(nil)
    try checks.check("r6 close: Cancelar brings the card back, the focus on «+ Añadir tarea»",view.taskPicker==nil && view.card != nil
        && window.firstResponder===view.card!.addTasks)
    picker=open();picker.close.performClick(nil)
    try checks.check("r6 close: ✕ does the same",view.taskPicker==nil && window.firstResponder===view.card?.addTasks)
    picker=open();picker.cancelOperation(nil)
    try checks.check("r6 close: esc does the same",view.taskPicker==nil && window.firstResponder===view.card?.addTasks)
    picker=open()
    picker.rows[2].check.performClick(nil);picker.rows[0].check.performClick(nil)
    picker.add.performClick(nil)
    let card=view.card
    try checks.check("r6 close: Añadir brings the card back, the focus on the first added row («Llamar al seguro»)",view.taskPicker==nil && card != nil
        && card!.listTasks.map(\.id)==["x","c","a"] && window.firstResponder===card!.control(for:"c") && card!.focusedTask=="c" && card!.focusedControl===card!.control(for:"c"))
    // The caller writes later: the card comes back on «+ Añadir tarea», then the row takes the focus when it arrives.
    writesNow=false
    picker=open();picker.rows[1].check.performClick(nil);picker.add.performClick(nil)
    let waiting=window.firstResponder===view.card?.addTasks
    current.blockTasks.append(PlannerBlockTask(id:"b",title:"Práctica 4 · Bases de datos"))
    view.update(view.state)
    try checks.check("r6 close: an add written later takes the focus to its row once it is in the card",waiting
        && window.firstResponder===view.card?.control(for:"b"))
    window.close()
}

/// Tasks in another block are left out until the search has text; then the matches follow the others under «En otros
/// bloques», each with where it is planned as its subtitle and in its name.
private func elsewhereChecks(_ folder:URL,_ checks:Checks)throws{
    for (name,dark) in [("light",false),("dark",true)]{
        let (view,window)=scenePlanner(dark:dark)
        view.showTaskPicker("focus",choices:free+planned){_ in}
        let picker=view.taskPicker!
        try checks.check(name+" r6 elsewhere: without a search only the tasks in no other block show",picker.shown.map(\.id)==["a","b","c","d"]
            && picker.sectionTop==nil && picker.rows.count==4 && picker.list.subviews.filter{$0 is BlockButton}.count==8 && picker.status.isHidden)
        picker.search.field.stringValue="prepar";picker.filter("prepar");picker.layoutSubtreeIfNeeded()
        let ids=picker.shown.map(\.id),section=picker.sectionTop ?? -1
        try checks.check(name+" r6 elsewhere: a search shows the others' matches after the free ones, under «En otros bloques» [\(ids)]",
            ids==["d","e","f"] && section==PlannerTaskPicker.rowHeight && picker.rowTops==[0,section+PlannerTaskPicker.sectionHeight,section+PlannerTaskPicker.sectionHeight+PlannerTaskPicker.rowHeight]
            && PlannerTaskPicker.elsewhereTitle=="En otros bloques")
        try checks.check(name+" r6 elsewhere: each shows where it is planned, as subtitle and in its name",
            PlannerTaskPicker.subtitle(picker.shown[1])=="En «Finanzas» · Hoy 16:00" && PlannerTaskPicker.subtitle(picker.shown[0])==""
            && picker.rows[1].check.accessibilityLabel()=="«Preparar el presupuesto», Budgy · Notion, En «Finanzas» · Hoy 16:00"
            && picker.rows[2].check.accessibilityLabel()=="«Preparar las diapositivas», Universidad · Todoist, En «Clase» · Mañana 10:00"
            && picker.rows.allSatisfy{$0.check.frame.minY>=0} && picker.rows[1].check.frame.minY>section+PlannerTaskPicker.sectionHeight-0.5)
        // A row of the section is picked like any other.
        picker.rows[1].check.performClick(nil)
        try checks.check(name+" r6 elsewhere: a task planned elsewhere can be picked",picker.picked==["e"] && picker.add.title=="Añadir 1")
        window.makeFirstResponder(picker.search.field)
        try snapshot(picker,folder.appendingPathComponent("r6-picker-busqueda-en-otros-bloques-\(name).png"))
        picker.search.field.stringValue="";picker.filter("")
        try checks.check(name+" r6 elsewhere: clearing the search hides them again",picker.shown.map(\.id)==["a","b","c","d"] && picker.sectionTop==nil)
        window.close()
    }
    // Every choice planned elsewhere: the list says how to find them.
    let (view,window)=scenePlanner()
    view.showTaskPicker("focus",choices:planned){_ in}
    try checks.check("r6 elsewhere: only tasks in other blocks, the list is empty until a search",view.taskPicker!.shown.isEmpty
        && view.taskPicker!.listHeight>=3*PlannerTaskPicker.rowHeight)
    window.close()
}

/// In ever shorter windows the card's list ends on a whole row at every resting offset: the row its bottom edge cuts is
/// hidden by the card's background (nothing of it drawn) and takes no click.
private func wholeRowChecks(_ folder:URL,_ checks:Checks)throws{
    let long="Preparar la entrega final del trabajo de fin de grado con todos los anexos, la bibliografía revisada y la presentación"
    let tasks=(0..<8).map{PlannerBlockTask(id:"t\($0)",title:"Tarea \($0+1) del bloque")}
    let value=sceneDetail(title:long,tasks:tasks)
    for (name,dark) in [("light",false),("dark",true)]{
        var height:CGFloat=520,cuts=0,shot=false
        while height>=150{
            let (view,window)=scenePlanner(height:height,dark:dark)
            view.detail={ $0=="focus" ? value:nil }
            view.showDetail("focus")
            guard let card=view.card,card.scrolls else {window.close();height-=10;continue}
            let clip=card.scroll.contentView
            var pixelChecked=false
            for stop in [0]+card.scrollStops{
                clip.scroll(to:NSPoint(x:0,y:stop));card.scroll.reflectScrolledClipView(clip)
                guard let cut=card.cutLine else {continue}
                cuts+=1
                let bounds=clip.bounds,rect=card.edgeMask.maskRect
                // Nothing whole is hidden, the cut line is: the mask starts at its top and reaches the edge.
                let shown=card.checks.filter{$0.frame.maxY<=card.visibleBottom+0.5 && $0.frame.minY>=bounds.minY-0.5}
                try checks.check(name+" r6 whole rows: at \(Int(height)) pt, offset \(Int(stop)), the cut line is hidden from its top to the edge",
                    rect != nil && abs(rect!.minY-(cut.top-bounds.minY))<0.5 && abs(rect!.maxY-bounds.height)<0.5
                    && card.visibleBottom==cut.top && card.checks.allSatisfy{$0.frame.maxY<=cut.top+0.5 || $0.frame.minY>=cut.top-0.5}
                    && card.lineBands.allSatisfy{$0.bottom<=cut.top+0.5 || $0.top>=cut.top-0.5 || $0.bottom<=bounds.minY+0.5})
                // A click on what is hidden lands on the mask, not on a row.
                let hidden=view.convert(NSPoint(x:rect!.midX,y:rect!.midY),from:card.edgeMask)
                let visible=view.convert(NSPoint(x:card.scroll.bounds.midX,y:max(0,rect!.minY-14)),from:card.edgeMask)
                let onMask=card.hitTest(view.convert(hidden,to:card.superview)),onRow=card.hitTest(view.convert(visible,to:card.superview))
                try checks.check(name+" r6 whole rows: the hidden band takes the click, the rows above keep theirs [clip \(bounds), cut \(cut), mask \(rect!), whole rows \(shown.count), \(String(describing:onMask.map{type(of:$0)})) / \(String(describing:onRow.map{type(of:$0)}))]",
                    onMask===card.edgeMask && onRow !== card.edgeMask && (!shown.isEmpty || stop<card.bodyInset-0.5))
                if !pixelChecked{
                    pixelChecked=true
                    try checks.check(name+" r6 whole rows: nothing of the cut row is drawn at \(Int(height)) pt [offset \(Int(stop))]",uniform(card,rect!))
                }
                if !shot && stop==0 && card.titleLimit==1 && !card.headerScrolls{
                    shot=true
                    try snapshot(view,folder.appendingPathComponent("r6-ventana-corta-filas-enteras-\(name).png"))
                }
            }
            window.close()
            height-=10
        }
        try checks.check(name+" r6 whole rows: some resting offsets cut a row and every one was hidden [\(cuts)], the short window pictured",cuts>0 && shot)
    }
}
/// The band under the mask's fade, drawn: every pixel the same colour (the card's background), so no box or text shows.
private func uniform(_ card:PlannerBlockCard,_ rect:NSRect)->Bool{
    card.layoutSubtreeIfNeeded()
    guard let rep=card.bitmapImageRepForCachingDisplay(in:card.bounds) else {return false}
    card.cacheDisplay(in:card.bounds,to:rep)
    let scale=CGFloat(rep.pixelsWide)/card.bounds.width
    let band=card.convert(rect,from:card.edgeMask)
    let top=band.minY+7,bottom=band.maxY-1
    guard bottom>top else {return true}
    guard let reference=rep.colorAt(x:Int(30*scale),y:Int(top*scale)) else {return false}
    var y=top
    while y<bottom{
        var x:CGFloat=20
        while x<card.bounds.width-24{
            guard let color=rep.colorAt(x:Int(x*scale),y:Int(y*scale)) else {return false}
            if abs(color.redComponent-reference.redComponent)>0.02 || abs(color.greenComponent-reference.greenComponent)>0.02
                || abs(color.blueComponent-reference.blueComponent)>0.02 {return false}
            x+=2
        }
        y+=1
    }
    return true
}
