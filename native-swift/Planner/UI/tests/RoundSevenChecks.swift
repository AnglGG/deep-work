import AppKit
@testable import PlannerUI

/// Round 7 of the audit: a block's primary action (VoiceOver's press and ↵) opens its card, as a click; starting,
/// finishing and resuming stay explicit custom actions and menu items. Unchecked boxes have a ≥ 3:1 outline in both
/// themes. The picker's empty message and result count reach VoiceOver (a static text, the list's name and an
/// announcement once the search rests). A block that has not started offers no «Hecha» in the picker. The running
/// block's card keeps «+ Añadir tarea» and «Sacar del bloque» (`listEditable`) while its event fields stay read-only.
func roundSevenChecks(_ root:URL,_ checks:Checks)throws{
    let folder=root.appendingPathComponent("ronda7",isDirectory:true)
    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    try primaryActionChecks(checks)
    try outlineChecks(folder,checks)
    try pickerVoiceOverChecks(checks)
    try allowDoneChecks(folder,checks)
    try listEditableChecks(folder,checks)
}

private let tasks:[PlannerBlockDetail.Task]=[
    .init(id:"a",title:"Conectar pagos con Stripe",subtitle:"CutMax · Todoist",logo:nil),
    .init(id:"b",title:"Práctica 4 · Bases de datos",subtitle:"Universidad · Notion",logo:nil),
    .init(id:"c",title:"Llamar al seguro",subtitle:"Personal · Recordatorios",logo:nil),
    .init(id:"d",title:"Preparar la demo",subtitle:"",logo:nil)]
/// The block under way (13:00 – 15:00, now 13:30), a finished one that can go on, and the coming afternoon block.
private func runningBlock()->PlannerItem{
    var item=PlannerItem(id:"run",kind:.block,title:"Bloque de la mañana",start:at(13),end:at(15),depth:.deep,editable:true)
    item.active=true;item.session=span(13,13.5);return item
}
private func finishedBlock()->PlannerItem{
    var item=PlannerItem(id:"past",kind:.block,title:"Correo y avisos",start:at(11),end:at(12.75),depth:.shallow,editable:true)
    item.finished=true;item.resumable=true;item.session=span(11,12);return item
}
private func detail(_ id:String,editable:Bool=true)->PlannerBlockDetail{
    PlannerBlockDetail(id:id,title:id,when:"Lunes, 9 de noviembre",color:Theme.deep,calendar:"Google · Personal",editable:editable)
}

/// VoiceOver's press and ↵ open the card of the running, the coming and the finished block alike; nothing starts,
/// finishes or resumes until its own action or menu item is chosen. «Abrir» is the only menu item on ↵.
private func primaryActionChecks(_ checks:Checks)throws{
    let items=[runningBlock(),finishedBlock(),sceneBlock]
    let (view,window)=scenePlanner(items:items)
    view.scroll(toHour:10.5)
    view.detail={ id in ["run","past","focus"].contains(id) ? detail(id):nil }
    var log:[String]=[]
    view.onStart={log.append("start:"+$0)};view.onFinish={log.append("finish:"+$0)};view.onResume={log.append("resume:"+$0)}
    let grid=view.grid
    for id in ["run","past","focus"]{
        view.closeDetail();grid.select(nil)
        let item=grid.itemViews[id]!
        try checks.check("r7 primary: VoiceOver's press on «\(id)» opens its card (as a click) and starts nothing [\(log)]",
            item.accessibilityPerformPress() && view.card?.detail.id==id && view.selectedID==id && log.isEmpty)
    }
    // The explicit actions are still there, one per state, and each does its own thing.
    let actions=["run","past","focus"].map{grid.itemViews[$0]!.accessibilityCustomActions()?.map(\.name) ?? []}
    try checks.check("r7 primary: Terminar / Reanudar / Empezar stay as custom actions [\(actions)]",
        actions==[[PlannerStartButton.finishLabel],[PlannerStartButton.resumeLabel],[PlannerStartButton.startLabel]])
    for id in ["run","past","focus"]{ _=grid.itemViews[id]!.accessibilityCustomActions()![0].handler!() }
    try checks.check("r7 primary: each custom action runs its own callback [\(log)]",log==["finish:run","resume:past","start:focus"])
    log.removeAll()
    // ↵ on the selected block (the coming one, which ↵ used to start) opens its card.
    view.closeDetail()
    window.makeFirstResponder(grid);grid.select("focus",grip:false)
    try checks.check("r7 primary: ↵ on the coming block opens its card and does not start it [\(log)]",
        view.handleKey(key(36,chars:"\r",window:window)) && view.card?.detail.id=="focus" && log.isEmpty)
    view.closeDetail();window.makeFirstResponder(grid);grid.select("run",grip:false)
    try checks.check("r7 primary: ↵ on the running block opens its card and does not finish it [\(log)]",
        view.handleKey(key(76,chars:"\u{3}",window:window)) && view.card?.detail.id=="run" && log.isEmpty)
    // The menu: «Abrir ↵», then the explicit item of each state, none of them on ↵.
    for (id,label) in [("run",PlannerStartButton.finishLabel),("past",PlannerStartButton.resumeLabel),("focus","Empezar ahora")]{
        let menu=grid.contextMenu(for:grid.state.items.first{$0.id==id})
        let open=menu.items.first{$0.title=="Abrir"},explicit=menu.items.first{$0.title==label}
        let onReturn=menu.items.filter{$0.keyEquivalent=="\r"}.map(\.title)
        try checks.check("r7 primary: «\(id)»'s menu has «Abrir ↵» and «\(label)» with no ↵ [\(onReturn)]",
            open?.keyEquivalent=="\r" && open?.keyEquivalentModifierMask==[] && explicit != nil && explicit!.keyEquivalent != "\r" && onReturn==["Abrir"])
        (explicit as! PlannerMenuItem).run()
    }
    try checks.check("r7 primary: the menu items still start, finish and resume [\(log)]",log==["finish:run","resume:past","start:focus"])
    window.close()
}

/// WCAG relative luminance and contrast, from sRGB components.
private func r7Luminance(_ color:NSColor)->CGFloat{
    let c=color.usingColorSpace(.sRGB)!
    func f(_ v:CGFloat)->CGFloat{v<=0.03928 ? v/12.92:pow((v+0.055)/1.055,2.4)}
    return 0.2126*f(c.redComponent)+0.7152*f(c.greenComponent)+0.0722*f(c.blueComponent)
}
private func r7Contrast(_ a:NSColor,_ b:NSColor)->CGFloat{
    let x=r7Luminance(a),y=r7Luminance(b);return (max(x,y)+0.05)/(min(x,y)+0.05)
}
private func resolved(_ color:NSColor,_ name:NSAppearance.Name)->NSColor{
    var value=color;NSAppearance(named:name)!.performAsCurrentDrawingAppearance{value=color.usingColorSpace(.sRGB)!};return value
}
/// The view as drawn, in the window's own colour space (never a device one).
private func r7Render(_ view:NSView)->NSBitmapImageRep{
    view.layoutSubtreeIfNeeded()
    let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
    view.cacheDisplay(in:view.bounds,to:rep);return rep
}
private func shot(_ view:NSView,_ url:URL)throws{ try r7Render(view).representation(using:.png,properties:[:])!.write(to:url) }

/// `Theme.controlOutline` is ≥ 3:1 against the popover, control, surface and card fills in light and dark, with and
/// without «Aumentar contraste»; the drawn outline of an unchecked box in the card and the picker measures ≥ 3:1 too.
private func outlineChecks(_ folder:URL,_ checks:Checks)throws{
    let saved=Theme.systemIncreasesContrast;defer{Theme.systemIncreasesContrast=saved}
    Theme.systemIncreasesContrast=false
    let fills:[(String,NSColor)]=[("popBackground",Theme.popBackground),("control",Theme.control),("surface",Theme.surface),("card",Theme.card)]
    for name in [NSAppearance.Name.aqua,.darkAqua,.accessibilityHighContrastAqua,.accessibilityHighContrastDarkAqua]{
        let ratios=fills.map{($0.0,r7Contrast(resolved(Theme.controlOutline,name),resolved($0.1,name)))}
        let old=r7Contrast(resolved(Theme.lineStrong,.aqua),resolved(Theme.popBackground,.aqua))
        try checks.check("r7 outline: controlOutline ≥ 3:1 on every fill under \(name.rawValue) [\(ratios.map{"\($0.0) \(String(format:"%.2f",$0.1))"})] (lineStrong was \(String(format:"%.2f",old)))",
            ratios.allSatisfy{$0.1>=3})
    }
    // Drawn: an unchecked box's left edge against the card's background beside it.
    var value=sceneDetail(tasks:[PlannerBlockTask(id:"x",title:"Revisar la PR"),PlannerBlockTask(id:"y",title:"Preparar la demo"),
        PlannerBlockTask(id:"z",title:"Leer el enunciado",outcome:.complete)])
    value.closable=true
    for (name,dark) in [("light",false),("dark",true)]{
        let (view,window)=scenePlanner(dark:dark)
        view.detail={ $0=="focus" ? value:nil }
        view.showDetail("focus")
        let card=view.card!
        func measured(_ check:BlockButton,in host:NSView)->(outline:CGFloat,back:NSColor?,edge:NSColor?){
            let rep=r7Render(host),scale=CGFloat(rep.pixelsWide)/host.bounds.width
            let box=(check.boxTop ?? (check.bounds.height-15)/2)+0.5+7
            var best:CGFloat=0,edge:NSColor?
            let back=host.convert(NSPoint(x:-5,y:box),from:check)
            guard let background=rep.colorAt(x:Int(back.x*scale),y:Int(back.y*scale)) else {return (0,nil,nil)}
            for dx in stride(from:-0.5,through:1.5,by:0.5){
                let p=host.convert(NSPoint(x:dx,y:box),from:check)
                if let color=rep.colorAt(x:Int(p.x*scale),y:Int(p.y*scale)){
                    let ratio=r7Contrast(color,background);if ratio>best{best=ratio;edge=color}
                }
            }
            return (best,background,edge)
        }
        let inCard=measured(card.checks[0],in:card)
        try checks.check(name+" r7 outline: the card's unchecked box is drawn ≥ 3:1 against the card [\(String(format:"%.2f",inCard.outline))]",inCard.outline>=3)
        try shot(view,folder.appendingPathComponent("r7-casillas-contorno-ficha-\(name).png"))
        view.closeDetail()
        view.showTaskPicker("focus",choices:tasks,allowDone:false){_ in}
        let picker=view.taskPicker!
        let inPicker=measured(picker.rows[1].check,in:picker)
        try checks.check(name+" r7 outline: the picker's unchecked box is drawn ≥ 3:1 against the picker [\(String(format:"%.2f",inPicker.outline))]",inPicker.outline>=3)
        picker.rows[0].check.performClick(nil)
        try shot(picker,folder.appendingPathComponent("r7-casillas-contorno-selector-\(name).png"))
        window.close()
    }
}

private func settle(_ seconds:TimeInterval){ RunLoop.current.run(until:Date().addingTimeInterval(seconds)) }

/// The empty message is a static text VoiceOver reads; the list is named with its count; a search that rests announces
/// the count once (fast typing announces only the last), the same search again says nothing, and opening says nothing.
private func pickerVoiceOverChecks(_ checks:Checks)throws{
    let (view,window)=scenePlanner()
    view.showTaskPicker("focus",choices:tasks){_ in}
    let picker=view.taskPicker!
    settle(PlannerTaskPicker.announceDelay+0.2)
    try checks.check("r7 picker VoiceOver: opening announces nothing; the list is a list named with its count; no empty text while rows show",
        picker.announcements.isEmpty && picker.list.accessibilityRole() == .list && picker.list.accessibilityLabel()=="Tareas: 4 tareas"
        && picker.status.isHidden && picker.status.accessibilityRole() == .staticText)
    for text in ["p","pr","pre","prep"]{ picker.search.field.stringValue=text;picker.filter(text) }
    try checks.check("r7 picker VoiceOver: while typing nothing is announced yet",picker.announcements.isEmpty)
    settle(PlannerTaskPicker.announceDelay+0.3)
    try checks.check("r7 picker VoiceOver: once the search rests, one announcement with its count [\(picker.announcements)]",
        picker.announcements==["1 tarea"] && picker.list.accessibilityLabel()=="Tareas: 1 tarea")
    picker.filter("prep");settle(PlannerTaskPicker.announceDelay+0.2)
    try checks.check("r7 picker VoiceOver: the same search again announces nothing [\(picker.announcements)]",picker.announcements==["1 tarea"])
    picker.search.field.stringValue="zzz";picker.filter("zzz");settle(PlannerTaskPicker.announceDelay+0.3)
    try checks.check("r7 picker VoiceOver: no match: a visible static text «Ninguna tarea coincide», announced [\(picker.announcements)]",
        picker.announcements==["1 tarea","Ninguna tarea coincide"] && !picker.status.isHidden && picker.status.superview===picker.list
        && picker.status.accessibilityRole() == .staticText && picker.status.isAccessibilityElement()
        && picker.status.accessibilityValue() as? String=="Ninguna tarea coincide" && picker.list.accessibilityLabel()=="Tareas: Ninguna tarea coincide")
    picker.search.field.stringValue="";picker.filter("");settle(PlannerTaskPicker.announceDelay+0.3)
    try checks.check("r7 picker VoiceOver: clearing the search announces all of them again [\(picker.announcements)]",
        picker.announcements.last=="4 tareas" && picker.status.isHidden)
    // A search closed before it rests announces nothing.
    picker.search.field.stringValue="bases";picker.filter("bases");view.closeTaskPicker();settle(PlannerTaskPicker.announceDelay+0.2)
    try checks.check("r7 picker VoiceOver: a picker closed before its search rests stays quiet",picker.announcements.count==3)
    // No open tasks at all: the static text says so.
    view.showTaskPicker("focus",choices:[]){_ in}
    let empty=view.taskPicker!
    try checks.check("r7 picker VoiceOver: no open tasks, «No hay tareas abiertas» as a static text",!empty.status.isHidden
        && empty.status.accessibilityValue() as? String=="No hay tareas abiertas" && empty.list.accessibilityLabel()=="Tareas: No hay tareas abiertas")
    window.close()
}

/// `allowDone: false` (a block that has not started): picked rows get no «Hecha», nothing completes, and the check
/// takes the row's width. The default keeps «Hecha» for a block already started or past.
private func allowDoneChecks(_ folder:URL,_ checks:Checks)throws{
    for (name,dark) in [("light",false),("dark",true)]{
        let (view,window)=scenePlanner(dark:dark)
        var added:[[PlannerTaskPick]]=[]
        view.showTaskPicker("focus",choices:tasks,allowDone:false){added.append($0)}
        let picker=view.taskPicker!
        picker.rows[0].check.performClick(nil);picker.rows[2].check.performClick(nil)
        picker.toggleDone("a");picker.layoutSubtreeIfNeeded()
        try checks.check(name+" r7 allowDone false: picked rows show no «Hecha» (not even hidden in the list), nothing to complete",
            !picker.allowDone && picker.rows.allSatisfy{$0.done.superview==nil} && picker.complete.values.allSatisfy{ !$0 }
            && picker.rows[0].check.frame.maxX>=picker.list.frame.width-8.5)
        window.makeFirstResponder(picker.rows[2].check)
        try shot(picker,folder.appendingPathComponent("r7-selector-bloque-futuro-sin-hecha-\(name).png"))
        picker.add.performClick(nil)
        try checks.check(name+" r7 allowDone false: Añadir only adds",added==[[PlannerTaskPick(id:"a",complete:false),PlannerTaskPick(id:"c",complete:false)]])
        view.showTaskPicker("focus",choices:tasks){_ in}
        let started=view.taskPicker!
        started.rows[0].check.performClick(nil)
        try checks.check(name+" r7 allowDone default: a started block's picked row still offers «Hecha»",started.allowDone
            && !started.rows[0].done.isHidden && started.rows[0].done.superview===started.list)
        window.close()
    }
}

/// `listEditable` follows `editable` unless set; set on a read-only block (the running one, whose stretch Google holds)
/// it brings back «+ Añadir tarea» and each row's «Sacar del bloque», while the pencil, duplicate and trash stay away.
private func listEditableChecks(_ folder:URL,_ checks:Checks)throws{
    var follows=detail("x",editable:false);let readOnly=follows.listEditable
    follows.editable=true;let own=follows.listEditable
    follows.editable=false;follows.listEditable=true
    try checks.check("r7 listEditable: follows editable by default (false, true) and keeps an explicit value",!readOnly && own
        && follows.listEditable && !follows.editable && PlannerBlockDetail(id:"y",title:"",when:"",color:Theme.deep,calendar:"").listEditable)
    var value=PlannerBlockDetail(id:"run",title:"Bloque de la mañana",when:"Lunes, 9 de noviembre · 13:00 – 15:00",color:Theme.deep,calendar:"Google · Personal",editable:false)
    value.listEditable=true;value.closable=true
    value.blockTasks=[PlannerBlockTask(id:"a",title:"Conectar pagos con Stripe",active:true),PlannerBlockTask(id:"b",title:"Práctica 4 · Bases de datos"),
        PlannerBlockTask(id:"c",title:"Llamar al seguro",outcome:.complete)]
    for (name,dark) in [("light",false),("dark",true)]{
        let (view,window)=scenePlanner(dark:dark,items:[runningBlock(),sceneBlock])
        view.scroll(toHour:12)
        var current=value
        view.detail={ $0=="run" ? current:nil }
        var asked:[String]=[],removed:[String]=[],edits:[String]=[]
        view.onAddTasks={asked.append($0)};view.onBlockTaskRemove={removed.append("\($0):\($1)")};view.onEdit={edits.append($0)}
        view.showDetail("run")
        let card=view.card!
        try checks.check(name+" r7 listEditable: the running block's card keeps «+ Añadir tarea» and every row's «×», without pencil, duplicate or trash",
            card.addTasks.superview===card.body && card.removes.count==3 && card.edit.isHidden && card.duplicate.isHidden && card.delete.isHidden
            && card.rows().contains{$0.row == .blockTasks})
        try checks.check(name+" r7 listEditable: each row offers «Sacar del bloque» to VoiceOver and in its menu",
            card.checks.allSatisfy{($0.accessibilityCustomActions() ?? []).map(\.name)==["Abrir tarea","Sacar del bloque"]}
            && card.checks[1].menu?.items.map(\.title)==["Abrir tarea","Sacar del bloque"])
        window.makeFirstResponder(card.checks[1])
        try checks.check(name+" r7 listEditable: ⌫ on a focused row takes it out of the block (never the block)",
            view.handleKey(key(51,chars:"\u{7f}",window:window)) && removed==["run:b"])
        try checks.check(name+" r7 listEditable: ⌘E does not edit the read-only event",!view.handleKey(key(14,chars:"e",flags:.command,window:window)) && edits.isEmpty)
        window.makeFirstResponder(card.addTasks)
        try shot(view,folder.appendingPathComponent("r7-bloque-en-curso-anadir-tarea-\(name).png"))
        card.addTasks.performClick(nil)
        try checks.check(name+" r7 listEditable: «+ Añadir tarea» asks for the running block's tasks",asked==["run"])
        // Without it (the old composition) the list is read-only again.
        current.listEditable=false;view.closeDetail();view.showDetail("run")
        try checks.check(name+" r7 listEditable: false hides «+ Añadir tarea» and the «×»",view.card!.addTasks.superview==nil && view.card!.removes.isEmpty)
        window.close()
    }
}
