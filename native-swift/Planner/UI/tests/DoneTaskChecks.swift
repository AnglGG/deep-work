import AppKit
@testable import PlannerUI

/// «Tareas hechas»: the block card lists the tasks done in its time and «+ Añadir» picks more from the open ones.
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
    try checks.check("The card lists «Tareas hechas» with «+ Añadir» on an editable block",
        card.rows().contains{$0.row == .doneTasks} && card.addTasks.superview===card && card.addTasks.frame.maxX<=PlannerBlockCard.width-8)
    try snapshot(card,root.appendingPathComponent("done-tasks-card.png"))
    card.addTasks.performClick(nil)
    try checks.check("«+ Añadir» asks for the block's tasks",asked==["sem"])
    var locked=detail;locked.editable=false;locked.doneTasks=[]
    try checks.check("A read-only block with no tasks shows no «Tareas hechas» row",!PlannerBlockCard(locked).rows().contains{$0.row == .doneTasks})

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
    try checks.check("«Hecha» shows only on picked tasks, checked by default",picker.picked==["c","b"]
        && !picker.rows[0].done.isHidden && !picker.rows[1].done.isHidden && picker.rows[2].done.isHidden)
    picker.rows[1].done.performClick(nil)
    try snapshot(picker,root.appendingPathComponent("done-tasks-picker.png"))
    picker.add.performClick(nil)
    try checks.check("«Añadir» sends the picks in order with «Hecha», and closes the picker",
        added==[[PlannerTaskPick(id:"c",complete:false),PlannerTaskPick(id:"b",complete:true)]] && view.taskPicker==nil)
    view.showTaskPicker("sem",choices:choices){added.append($0)}
    view.taskPicker!.cancelOperation(nil)
    try checks.check("esc closes the picker without adding",view.taskPicker==nil && added.count==1)
    try checks.check("Done-task fixtures stay hidden",!window.isVisible && !NSApp.isActive)
    window.close()
}
