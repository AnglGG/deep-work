import AppKit
@testable import PlannerUI

/// Round 5 of the audit: «Añadir tareas al bloque» never completes a pick by itself (each «Hecha» starts off and only an
/// explicit press turns it on; the button says «Añadir N»), the picker keeps its row controls by id so the focus stays
/// on the toggled row and VoiceOver hears project · origin, the open card follows every new state in place (and closes
/// when its block leaves), and a short window keeps one whole task row in sight (title on one line, then a scrolling
/// header).
func roundFiveChecks(_ root:URL,_ checks:Checks)throws{
    let folder=root.appendingPathComponent("ronda5",isDirectory:true)
    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    try pickerDefaultChecks(folder,checks)
    try pickerFocusChecks(folder,checks)
    try followModelChecks(folder,checks)
    try shortWindowChecks(folder,checks)
}

private let block=PlannerItem(id:"focus",kind:.block,title:"Bloque de mañana",start:at(15),end:at(17),depth:.deep,editable:true)
private let choices:[PlannerBlockDetail.Task]=[
    .init(id:"a",title:"Conectar pagos con Stripe",subtitle:"CutMax · Todoist",logo:nil),
    .init(id:"b",title:"Práctica 4 · Bases de datos",subtitle:"Universidad · Notion",logo:nil),
    .init(id:"c",title:"Llamar al seguro",subtitle:"Personal · Recordatorios",logo:nil),
    .init(id:"d",title:"Preparar la demo",subtitle:"",logo:nil)]
private func planner(height:CGFloat=640,dark:Bool=false,items:[PlannerItem]=[block])->(PlannerView,NSWindow){
    let view=PlannerView(state:state(.day,items:items));view.frame=NSRect(x:0,y:0,width:1110,height:height)
    let window=host(view,dark:dark);view.scroll(toHour:14)
    return (view,window)
}
private func detail(title:String="Bloque de mañana",tasks:[PlannerBlockTask])->PlannerBlockDetail{
    var value=PlannerBlockDetail(id:"focus",title:title,when:"Martes, 10 de noviembre · 15:00 – 17:00",color:Theme.deep,calendar:"Google · Personal",editable:true)
    value.blockTasks=tasks;return value
}

/// Picking two tasks adds both with «Hecha» off; the button reads «Añadir 2»; only a pressed «Hecha» completes.
private func pickerDefaultChecks(_ folder:URL,_ checks:Checks)throws{
    for (name,dark) in [("light",false),("dark",true)]{
        let (view,window)=planner(dark:dark)
        var added:[[PlannerTaskPick]]=[]
        view.showTaskPicker("focus",choices:choices){added.append($0)}
        let picker=view.taskPicker!
        try checks.check(name+" r5 picker: titled «Añadir tareas al bloque», for VoiceOver too",PlannerTaskPicker.title=="Añadir tareas al bloque"
            && picker.accessibilityLabel()=="Añadir tareas al bloque" && picker.add.title=="Añadir" && !picker.add.isEnabled)
        picker.rows[0].check.performClick(nil);picker.rows[1].check.performClick(nil)
        func off(_ button:BlockButton)->Bool{if case .check(false)=button.style{return true};return false}
        try checks.check(name+" r5 picker: two picks, both «Hecha» shown and off, nothing to complete",picker.picked==["a","b"]
            && !picker.rows[0].done.isHidden && !picker.rows[1].done.isHidden && picker.rows[2].done.isHidden
            && off(picker.rows[0].done) && off(picker.rows[1].done) && picker.complete==["a":false,"b":false]
            && (picker.rows[0].done.accessibilityValue() as? NSNumber)?.intValue==0)
        try checks.check(name+" r5 picker: the button says «Añadir 2»",picker.add.title=="Añadir 2" && picker.add.isEnabled
            && picker.add.accessibilityLabel()=="Añadir 2 tareas al bloque")
        window.makeFirstResponder(picker.search.field)
        try snapshot(picker,folder.appendingPathComponent("r5-picker-anadir-2-nada-hecha-\(name).png"))
        picker.add.performClick(nil)
        try checks.check(name+" r5 picker: «Añadir 2» adds both without completing either",
            added==[[PlannerTaskPick(id:"a",complete:false),PlannerTaskPick(id:"b",complete:false)]] && view.taskPicker==nil)
        // An explicit «Hecha» completes only that pick; unpicking and picking again starts off again.
        view.showTaskPicker("focus",choices:choices){added.append($0)}
        let again=view.taskPicker!
        again.rows[2].check.performClick(nil);again.rows[3].check.performClick(nil)
        again.rows[3].done.performClick(nil)
        again.rows[2].check.performClick(nil);again.rows[2].check.performClick(nil)
        try checks.check(name+" r5 picker: «Hecha» is only explicit, and a pick made again starts off",again.complete==["c":false,"d":true])
        again.commit()
        try checks.check(name+" r5 picker: only the pressed «Hecha» completes",added.last==[PlannerTaskPick(id:"d",complete:true),PlannerTaskPick(id:"c",complete:false)])
        window.close()
    }
}

/// Toggling keeps every control (same objects, by id) and the focus on the toggled row; search hides and shows rows
/// without new controls; each row's name carries project · origin.
private func pickerFocusChecks(_ folder:URL,_ checks:Checks)throws{
    let (view,window)=planner()
    view.showTaskPicker("focus",choices:choices){_ in}
    let picker=view.taskPicker!
    let before=picker.rows.map{(ObjectIdentifier($0.check),ObjectIdentifier($0.done))}
    func same()->Bool{picker.rows.count==before.count && zip(picker.rows,before).allSatisfy{ObjectIdentifier($0.check)==$1.0 && ObjectIdentifier($0.done)==$1.1}}
    try checks.check("r5 picker a11y: each row's name has its title and project · origin",
        picker.rows[0].check.accessibilityLabel()=="«Conectar pagos con Stripe», CutMax · Todoist"
        && picker.rows[1].check.accessibilityLabel()=="«Práctica 4 · Bases de datos», Universidad · Notion"
        && picker.rows[3].check.accessibilityLabel()=="«Preparar la demo»"
        && picker.rows[0].check.accessibilityRole() == .checkBox)
    // Keyboard: the second row has the focus and space presses it.
    window.makeFirstResponder(picker.rows[1].check)
    picker.rows[1].check.performClick(nil)
    try checks.check("r5 picker focus: a toggle keeps every control and the focus on the toggled row",same()
        && window.firstResponder===picker.rows[1].check && picker.picked==["b"] && picker.list.focusRect != nil)
    // The pointer from the search field: the toggled row takes the focus.
    window.makeFirstResponder(picker.search.field)
    picker.rows[2].check.performClick(nil)
    try checks.check("r5 picker focus: a row toggled from the search field takes the focus",same() && window.firstResponder===picker.rows[2].check)
    picker.rows[2].done.performClick(nil)
    try checks.check("r5 picker focus: «Hecha» pressed keeps its own focus and controls",same() && window.firstResponder===picker.rows[2].done
        && picker.complete["c"]==true && picker.rows[2].done.accessibilityLabel()=="Hecha: completar «Llamar al seguro» también en su origen")
    picker.rows[2].done.performClick(nil)
    window.makeFirstResponder(picker.rows[1].check)
    picker.rows[1].check.performClick(nil);picker.rows[1].check.performClick(nil)
    try checks.check("r5 picker focus: toggled twice, still the same row focused",same() && window.firstResponder===picker.rows[1].check && picker.picked==["c","b"])
    try snapshot(picker,folder.appendingPathComponent("r5-picker-fila-con-foco.png"))
    let kept=picker.rows[1].check
    picker.filter("bases");picker.filter("")
    try checks.check("r5 picker focus: a search reuses the rows' controls",same() && picker.rows[1].check===kept)
    try checks.check("r5 picker hidden",!window.isVisible && !NSApp.isActive)
    window.close()
}

/// The composition sends state on every render: an open card whose detail changed updates in place (same card, same
/// controls, focus and scroll), an unchanged one is left alone, and the card closes when its block leaves.
private func followModelChecks(_ folder:URL,_ checks:Checks)throws{
    let names=["Conectar pagos","Revisar la PR","Práctica 4","Llamar al seguro","Preparar la demo","Escribir el changelog",
        "Actualizar dependencias","Responder a Marta","Leer el paper","Corregir el onboarding","Exportar métricas","Cerrar la semana"]
    var current=detail(tasks:names.enumerated().map{PlannerBlockTask(id:"t\($0)",title:$1)})
    let (view,window)=planner(height:520)
    view.detail={ $0=="focus" ? current:nil }
    view.showDetail("focus")
    let card=view.card!,clip=card.scroll.contentView
    let controls=card.checks.map(ObjectIdentifier.init)
    window.makeFirstResponder(card.checks[10])
    window.makeFirstResponder(card.checks[6])
    let offset=clip.bounds.minY
    try checks.check("r5 follow: the card scrolls and row 7 has the focus [offset \(offset)]",card.scrolls && offset>0 && card.focusedTask=="t6")
    // Another surface (the notch, a refresh) completes row 7 and adds a task; the caller only re-sends state.
    current.blockTasks[6].outcome = .complete
    current.blockTasks.append(PlannerBlockTask(id:"t12",title:"Revisar el presupuesto"))
    view.update(view.state)
    try checks.check("r5 follow: a new state with a changed detail updates the open card in place",view.card===card
        && card.listTasks[6].done && card.listTasks.count==13 && card.detail==current)
    try checks.check("r5 follow: controls, focus and scroll stay",card.checks.prefix(12).map(ObjectIdentifier.init)==controls
        && window.firstResponder===card.checks[6] && abs(clip.bounds.minY-offset)<0.5)
    // The same state again with nothing changed: nothing moves.
    view.update(view.state)
    try checks.check("r5 follow: an unchanged detail leaves the card as it is",view.card===card && window.firstResponder===card.checks[6] && abs(clip.bounds.minY-offset)<0.5)
    // The block moves an hour later: the card follows it.
    var moved=view.state;moved.items=[PlannerItem(id:"focus",kind:.block,title:"Bloque de mañana",start:at(16),end:at(18),depth:.deep,editable:true)]
    let oldY=card.frame.minY,oldArrow=card.arrowY
    view.update(moved)
    // A tall card stays pinned to the room; its arrow (and a shorter card's frame) follows the block an hour down.
    try checks.check("r5 follow: the card points at its moved block [\(oldY),\(oldArrow) → \(card.frame.minY),\(card.arrowY)]",
        view.card===card && abs((card.frame.minY+card.arrowY)-(oldY+oldArrow))>20)
    // The block is gone (deleted elsewhere): the card closes.
    var gone=view.state;gone.items=[]
    view.update(gone)
    try checks.check("r5 follow: the card closes when its block leaves the state",view.card==nil && !view.detailShown)
    // A detail the caller no longer has closes it too.
    view.update(moved);view.showDetail("focus")
    try checks.check("r5 follow: reopened",view.card != nil)
    view.detail={_ in nil}
    view.update(view.state)
    try checks.check("r5 follow: a detail answered nil closes the card",view.card==nil)
    // The picker closes with its block.
    view.showTaskPicker("focus",choices:choices){_ in}
    view.update(gone)
    try checks.check("r5 follow: the task picker closes when its block leaves",view.taskPicker==nil)
    window.close()
}

/// A long title in ever shorter windows: first the title goes to one line with a whole task row under the header; in
/// the shortest, the title and time scroll with the rows and the first rest shows a whole row under the toolbar.
private func shortWindowChecks(_ folder:URL,_ checks:Checks)throws{
    let long="Preparar la entrega final del trabajo de fin de grado con todos los anexos, la bibliografía revisada y la presentación"
    let tasks=(0..<8).map{PlannerBlockTask(id:"t\($0)",title:"Tarea \($0+1) del bloque")}
    let value=detail(title:long,tasks:tasks)
    func whole(_ card:PlannerBlockCard)->Bool{
        let clip=card.scroll.contentView.bounds
        return card.checks.contains{clip.contains($0.frame.insetBy(dx:0,dy:-1))}
    }
    var oneLine=false,scrolling=false
    for (name,dark) in [("light",false),("dark",true)]{
        var height:CGFloat=480
        var sawOneLine=false,sawScrolling=false
        while height>=150{
            let (view,window)=planner(height:height,dark:dark)
            view.detail={ $0=="focus" ? value:nil }
            view.showDetail("focus")
            guard let card=view.card else {window.close();height-=10;continue}
            let room=card.rowRoom(card.frame.height)
            if !sawOneLine && card.titleLimit==1 && !card.headerScrolls{
                sawOneLine=true
                try checks.check(name+" r5 short: at \(Int(height)) pt the title takes one line («…», whole in the tooltip) and a whole row shows [room \(room)]",
                    card.titleLines.count==1 && card.titleLines[0].hasSuffix("…") && card.toolTip==long && card.accessibilityLabel()==long
                    && room>=PlannerBlockCard.minimumRowRoom-0.5 && whole(card) && card.scroll.frame.minY==card.headerHeight
                    && card.frame.maxY<=view.cardRoom.maxY+0.5)
                try snapshot(view,folder.appendingPathComponent("r5-ventana-corta-titulo-una-linea-\(name).png"))
            }
            if !sawScrolling && card.headerScrolls{
                sawScrolling=true
                let clip=card.scroll.contentView
                try checks.check(name+" r5 short: at \(Int(height)) pt only the toolbar stays fixed, title and time scroll with the rows",
                    card.scroll.frame.minY==PlannerBlockCard.headHeight && card.bodyInset>0 && card.rows().first!.y>=card.bodyInset
                    && card.titleLines.count==1 && card.frame.maxY<=view.cardRoom.maxY+0.5)
                // The first rest past the title that the list comes to shows a whole row.
                let rest=card.scrollStops.first{stop in
                    guard stop>=card.bodyInset-0.5 else {return false}
                    clip.scroll(to:NSPoint(x:0,y:stop));card.scroll.reflectScrolledClipView(clip);return whole(card)}
                try checks.check(name+" r5 short: scrolled to the rows, a whole task row shows [room \(room), rest \(String(describing:rest))]",rest != nil && whole(card))
                try snapshot(view,folder.appendingPathComponent("r5-ventana-minima-cabecera-desplaza-\(name).png"))
            }
            // Never fewer than one whole row's room once the header gives way, as long as the card has any room at all.
            if card.titleLimit==2 && card.scrolls{
                try checks.check(name+" r5 short: two lines only while a whole row fits under them [\(Int(height)) pt, room \(room)]",room>=PlannerBlockCard.minimumRowRoom-0.5)
            }
            window.close()
            if sawOneLine && sawScrolling {break}
            height-=10
        }
        oneLine=oneLine||sawOneLine;scrolling=scrolling||sawScrolling
        try checks.check(name+" r5 short: both steps reached (one line, then a scrolling header)",sawOneLine && sawScrolling)
    }
    _ = (oneLine,scrolling)
}
