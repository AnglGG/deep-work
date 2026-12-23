import AppKit
@testable import PlannerUI

/// «Tareas del bloque»: one list in the block card — the block's checklist and the tasks noted done in it (by id, never
/// twice), each with its check, and «Añadir tarea» as its last entry, which picks more from the open ones.
func doneTaskChecks(_ root:URL,_ checks:Checks)throws{
    let deep=sem
    let view=PlannerView(state:state(.day,items:[deep]));view.frame=NSRect(x:0,y:0,width:960,height:700)
    let window=host(view);view.scroll(toHour:8)
    var detail=PlannerBlockDetail(id:"sem",title:deep.title,when:"Lunes, 9 de noviembre · 9:00 – 11:00",color:Theme.deep,calendar:"Google · Personal")
    detail.doneTasks=[.init(id:"a",title:"Leer el enunciado",subtitle:"Universidad · Todoist",logo:nil)]
    view.detail={ $0=="sem" ? detail:nil }
    var asked:[String]=[]
    view.onAddTasks={asked.append($0)}
    view.showDetail("sem")
    let card=view.card!
    try checks.check("A task noted done shows as a done row of «Tareas del bloque», with «Añadir tarea» as the list's last entry",
        card.rows().filter{$0.row == .blockTasks}.count==1 && card.listTasks==[.init(id:"a",title:"Leer el enunciado",done:true,active:false)]
        && card.checks.count==1 && card.addTasks.superview===card.body && card.addTasks.title=="+ Añadir tarea"
        && card.addTasks.frame.minX<PlannerBlockCard.textX && // its words, not its frame, are in the column of text
         card.addTasks.frame.minY>=card.checks[0].frame.maxY
        && card.addTasks.frame.maxX<=PlannerBlockCard.width-8)
    try snapshot(card,root.appendingPathComponent("done-tasks-card.png"))
    card.addTasks.performClick(nil)
    try checks.check("«Añadir tarea» asks for the block's tasks",asked==["sem"])
    var locked=detail;locked.editable=false;locked.doneTasks=[]
    try checks.check("A read-only block with no tasks shows no «Tareas del bloque»",!PlannerBlockCard(locked).rows().contains{$0.row == .blockTasks})
    locked.doneTasks=detail.doneTasks
    let readOnly=PlannerBlockCard(locked)
    try checks.check("A read-only block lists its done tasks, without «Añadir tarea»",readOnly.rows().contains{$0.row == .blockTasks}
        && readOnly.listTasks.count==1 && readOnly.addTasks.superview==nil)
    try mergedListChecks(root,checks)
    try cardScrollChecks(root,checks)

    let choices:[PlannerBlockDetail.Task]=[.init(id:"b",title:"Redactar introducción",subtitle:"Universidad · Todoist",logo:nil),
        .init(id:"c",title:"Revisión de código",subtitle:"CutMax · Todoist",logo:nil),.init(id:"d",title:"Diseñar gráfico",subtitle:"",logo:nil)]
    var added:[[PlannerTaskPick]]=[]
    view.showTaskPicker("sem",choices:choices){added.append($0)}
    let picker=view.taskPicker!
    try checks.check("The picker lists the open tasks and takes the search",picker.rows.count==3 && picker.shown.count==3
        && window.firstResponder===picker.search.field.currentEditor())
    picker.filter("diseÑAR GRAFICO")
    try checks.check("Search ignores case and accents",picker.shown.map(\.id)==["d"])
    picker.filter("")
    picker.rows[1].check.performClick(nil);picker.rows[0].check.performClick(nil)
    try checks.check("«Hecha» shows only on picked tasks, off by default",picker.picked==["c","b"]
        && !picker.rows[0].done.isHidden && !picker.rows[1].done.isHidden && picker.rows[2].done.isHidden && picker.complete.values.allSatisfy{ !$0 })
    picker.rows[0].done.performClick(nil)
    try snapshot(picker,root.appendingPathComponent("done-tasks-picker.png"))
    picker.add.performClick(nil)
    try checks.check("«Añadir» sends the picks in order, completed only where «Hecha» was pressed, and closes the picker",
        added==[[PlannerTaskPick(id:"c",complete:false),PlannerTaskPick(id:"b",complete:true)]] && view.taskPicker==nil)
    view.showTaskPicker("sem",choices:choices){added.append($0)}
    view.taskPicker!.cancelOperation(nil)
    try checks.check("esc closes the picker without adding",view.taskPicker==nil && added.count==1)
    try checks.check("Done-task fixtures stay hidden",!window.isVisible && !NSApp.isActive)
    window.close()
}

/// One list: the checklist first, then the tasks noted done that it lacks; a task in both shows once, by id (two tasks
/// with the same title stay two rows). Each check sends its task's id: done → reopen, open → complete.
func mergedListChecks(_ root:URL,_ checks:Checks)throws{
    var detail=PlannerBlockDetail(id:"b",title:"Bloque",when:"Lunes · 15:00 – 17:00",color:Theme.deep,calendar:"Google · Personal")
    detail.blockTasks=[PlannerBlockTask(id:"t1",title:"Llamar al gestor"),PlannerBlockTask(id:"t2",title:"Revisar presupuesto",outcome:.complete),
                       PlannerBlockTask(id:"t3",title:"Llamar al gestor",active:true)]
    detail.doneTasks=[.init(id:"t2",title:"Revisar presupuesto",subtitle:"",logo:nil),.init(id:"d1",title:"Leer el enunciado",subtitle:"",logo:nil),
                      .init(id:"d1",title:"Leer el enunciado",subtitle:"",logo:nil)]
    let card=PlannerBlockCard(detail)
    var sent:[String]=[];card.onOutcome={sent.append("\($0):\($1.rawValue)")}
    try checks.check("merged list: checklist then the done tasks it lacks, each id once, same titles kept apart",
        card.listTasks.map(\.id)==["t1","t2","t3","d1"] && card.listTasks.map(\.done)==[false,true,false,true]
        && card.listTasks.map(\.active)==[false,false,true,false] && card.checks.count==4)
    card.checks[0].performClick(nil);card.checks[1].performClick(nil);card.checks[3].performClick(nil)
    try checks.check("each check sends its task's id: open → complete, done → reopen",sent==["t1:complete","t2:missed","d1:missed"])
    let frames=card.checks.map(\.frame)
    try checks.check("each check takes its row, one under the other, short of «ahora» on the active one",
        zip(frames,frames.dropFirst()).allSatisfy{abs($1.minY-$0.minY-PlannerBlockCard.taskRow)<0.01}
        && frames.allSatisfy{$0.minX==PlannerBlockCard.textX} && frames[2].width<frames[0].width
        && card.checks.allSatisfy{($0.accessibilityLabel() ?? "").hasPrefix("«")})
    for dark in [true]{
        let holder=NSView(frame:NSRect(x:0,y:0,width:PlannerBlockCard.width+20,height:card.frame.height+20))
        let copy=PlannerBlockCard(detail);copy.frame.origin=NSPoint(x:10,y:10);holder.addSubview(copy)
        let window=host(holder,dark:dark)
        try snapshot(holder,root.appendingPathComponent("block-card-merged-list\(dark ? "-dark":"").png"))
        window.close()
    }
}

/// A block with twelve tasks: the card stops at the calendar's visible height (6 pt off each edge) and scrolls its rows;
/// a control reached with ⇥ is scrolled into view. A short card keeps its natural height.
func cardScrollChecks(_ root:URL,_ checks:Checks)throws{
    let titles=["Conectar pagos con Stripe","Revisar PR de marketing-hub","Práctica 4 · Bases de datos","Llamar al seguro","Preparar la demo",
                "Escribir el changelog","Actualizar dependencias","Responder a Marta","Leer el paper de atención","Corregir el onboarding",
                "Exportar métricas","Cerrar la semana"]
    var detail=PlannerBlockDetail(id:"focus",title:"Bloque de foco de la tarde",when:"Lunes, 9 de noviembre · 15:00 – 17:00",color:Theme.deep,calendar:"Google · Personal")
    detail.blockTasks=titles.enumerated().map{PlannerBlockTask(id:"t\($0)",title:$1,outcome:$0<3 ? .complete:nil,active:$0==3)}
    detail.doneTasks=[.init(id:"t1",title:titles[1],subtitle:"",logo:nil),.init(id:"x",title:"Contestar a la gestoría",subtitle:"",logo:nil)]
    detail.closable=true
    let block=PlannerItem(id:"focus",kind:.block,title:detail.title,start:at(15),end:at(17),depth:.deep,editable:true)
    for dark in [true]{
        let name=dark ? "dark":"light"
        let view=PlannerView(state:state(.day,items:[block]));view.frame=NSRect(x:0,y:0,width:1110,height:500)
        let window=host(view,dark:dark);view.scroll(toHour:14)
        view.detail={ $0=="focus" ? detail:nil }
        view.showDetail("focus")
        let card=view.card!,room=view.cardRoom,clip=card.scroll.contentView
        try checks.check(name+" twelve tasks: thirteen rows (the shared id once) and «Añadir tarea»",card.listTasks.count==13 && card.checks.count==13
            && Set(card.listTasks.map(\.id)).count==13 && card.listTasks.last?.id=="x")
        try checks.check(name+" the card is capped at the calendar's visible height less 6 pt each side and scrolls its rows",
            card.naturalHeight>room.height && abs(card.frame.height-room.height)<0.5 && card.frame.minY>=room.minY-0.01
            && card.frame.maxY<=room.maxY+0.01 && card.scrolls && card.body.frame.height>clip.bounds.height
            && card.scroll.frame.minY==card.headerHeight && card.scroll.frame.maxY<=card.frame.height)
        try checks.check(name+" the toolbar stays outside the scrolled rows",[card.edit,card.duplicate,card.delete,card.close].allSatisfy{$0.superview===card && $0.frame.maxY<=PlannerBlockCard.headHeight})
        try snapshot(view,root.appendingPathComponent("\(name)-block-card-12-tasks-top.png"))
        window.makeFirstResponder(card.addTasks)
        let bottom=clip.bounds
        try checks.check(name+" ⇥ to «Añadir tarea» scrolls it into view",window.firstResponder===card.addTasks && clip.bounds.minY>0
            && bottom.contains(card.addTasks.frame))
        try snapshot(view,root.appendingPathComponent("\(name)-block-card-12-tasks-scrolled.png"))
        window.makeFirstResponder(card.checks[0])
        try checks.check(name+" ⇥ back to the first check scrolls up to it",window.firstResponder===card.checks[0] && clip.bounds.contains(card.checks[0].frame))
        window.makeFirstResponder(card.checks[7])
        try checks.check(name+" a check in the middle comes into view whole",clip.bounds.contains(card.checks[7].frame))
        try checks.check(name+" card scroll hidden",!window.isVisible && !NSApp.isActive)
        window.close()
    }
    // Three tasks fit: the card keeps its natural height, nothing scrolls.
    var short=detail;short.blockTasks=Array(detail.blockTasks.prefix(3));short.doneTasks=[]
    let view=PlannerView(state:state(.day,items:[block]));view.frame=NSRect(x:0,y:0,width:1110,height:600)
    let window=host(view);view.scroll(toHour:14)
    view.detail={ $0=="focus" ? short:nil };view.showDetail("focus")
    try checks.check("a short card keeps its natural height and does not scroll",view.card.map{!$0.scrolls && $0.frame.height==$0.naturalHeight} == true)
    window.close()
}
