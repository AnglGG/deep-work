import AppKit
import enum MotionSystem.Theme
@testable import PlannerUI

/// Blocks like Google Calendar (BloquePopover, BloqueEditor, BloqueGestos): repetition wording, the card, the editor,
/// shortcuts, the repeat dialog and the undo toast, with renders in light and dark.
func blockChecks(_ root:URL,_ checks:Checks)throws{
    // Repetition: Google's RRULE both ways and the editor's wording.
    let saturday=Date(timeIntervalSince1970:1794736800) // dom 15 nov 2026, 10:00 UTC (the mockup's «sáb» date falls on a Sunday in 2026)
    let biweekly=PlannerRepeat(rules:["RRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=SU;COUNT=6"])
    try checks.check("repeat reads interval, days and count",biweekly?.interval==2 && biweekly?.weekdays==[7] && biweekly?.end == .count(6))
    try checks.check("repeat writes the same rule back",biweekly?.rules==["RRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=SU;COUNT=6"])
    try checks.check("repeat wording «Cada 2 semanas el domingo · 6 veces»",biweekly?.describe(saturday,utc)=="Cada 2 semanas el domingo · 6 veces")
    let presets=PlannerRepeat.presets(saturday,utc).map{$0.describe(saturday,utc)}
    try checks.check("Repetición presets for a Saturday \(presets)",presets==["Cada día","Cada semana el domingo","Cada mes el tercer domingo","Cada año el 15 de noviembre","Cada día laborable (lunes a viernes)"])
    let last=biweekly!.occurrences(from:saturday,utc).last!
    try checks.check("the sixth fortnightly Sunday is 24 January",utc.component(.month,from:last)==1 && utc.component(.day,from:last)==24)
    try checks.check("rules beyond the editor stay unread",PlannerRepeat(rules:["RRULE:FREQ=WEEKLY;BYSETPOS=2"])==nil && PlannerRepeat(rules:[])==nil)
    let monthly=PlannerRepeat(rules:["RRULE:FREQ=MONTHLY;BYDAY=3SU"])
    try checks.check("monthly nth weekday round trip",monthly?.describe(saturday,utc)=="Cada mes el tercer domingo" && monthly?.rules==["RRULE:FREQ=MONTHLY;BYDAY=3SU"])
    let until=PlannerRepeat(rules:["RRULE:FREQ=DAILY;UNTIL=20261120T235959Z"])
    try checks.check("until ends on that day",until!.occurrences(from:saturday,utc).count==6)

    // The editor: parse what people type and hand back the draft.
    let calendars=[PlannerBlockDraft.CalendarChoice(id:"personal",title:"Personal",source:"Google",color:Theme.googleColor("7")!),
                   PlannerBlockDraft.CalendarChoice(id:"uni",title:"Universidad",source:"Google",color:Theme.googleColor("6")!)]
    let task=PlannerBlockDetail.Task(id:"notion:arte",title:"Presentación de Arte",subtitle:"Universidad · Notion · 2 h",logo:nil)
    let base=PlannerBlockDraft(id:"ev1",title:"Tutoría de Arte",start:saturday,end:saturday.addingTimeInterval(3600),recurrence:biweekly!.rules,calendarID:"personal",
        calendars:calendars,task:task,notes:"Llevar el índice y las dudas del capítulo 3.")
    let editor=PlannerBlockEditor(base,calendar:utc);editor.usualCalendarID="personal";editor.frame=NSRect(x:0,y:0,width:1440,height:848)
    var saved:[PlannerBlockDraft]=[],cancelled=0
    editor.onSave={saved.append($0)};editor.onCancel={cancelled+=1}
    let editorWindow=host(editor)
    func invokeMenu(_ menu:NSMenu,_ title:String){ (menu.items.first{$0.title==title} as? PlannerMenuItem)?.invoke() }
    try checks.check("editor shows only the event's populated values and hides defaults",editor.title.stringValue=="Tutoría de Arte" && editor.start.dateValue==saturday && editor.end.dateValue==saturday.addingTimeInterval(3600)
        && !editor.repeatDetail.isHidden && editor.repeatDetail.title=="Cada 2 semanas el domingo · 6 veces"
        && !editor.taskList.isHidden && editor.taskList.rows.count==1 && !editor.notesScroll.isHidden
        && editor.calendarDetail.isHidden && editor.deepDetail.isHidden && editor.reminderDetail.isHidden && editor.meetDetail.isHidden)
    editor.start.dateValue=saturday.addingTimeInterval(6*3600);editor.end.dateValue=saturday.addingTimeInterval(7.5*3600);editor.title.stringValue="Tutoría Zoo";editor.notes.string="Índice"
    invokeMenu(editor.moreMenu(),"Añadir Google Meet")
    try checks.check("the block editor's «Guardar» is white too",editor.save.bezelColor == Theme.text && editor.save.tintProminence == .primary)
    editor.save.performClick(nil)
    let out=saved.last
    try checks.check("Guardar hands back times, title, Meet, rule, task, notes and hidden defaults (deep, calendar)",saved.count==1 && out?.start==saturday.addingTimeInterval(6*3600) &&
        out?.end==saturday.addingTimeInterval(7.5*3600) && out?.title=="Tutoría Zoo" && out?.addMeet==true &&
        out?.notes=="Índice" && out?.recurrence==biweekly!.rules && out?.task?.id=="notion:arte" && out?.deep==true && out?.calendarID=="personal")
    editor.end.dateValue=saturday.addingTimeInterval(5*3600);editor.readWhen()
    try checks.check("an end before the start is the next day's",editor.draft.end==saturday.addingTimeInterval(29*3600))
    editor.end.dateValue=saturday.addingTimeInterval(7.5*3600);editor.readWhen()
    invokeMenu(editor.moreMenu(),"Todo el día")
    try checks.check("Todo el día hides the times and duration and spans the day",editor.draft.allDay && editor.start.isHidden && editor.durationButton.isHidden && editor.draft.end.timeIntervalSince(editor.draft.start)==86400)
    invokeMenu(editor.moreMenu(),"Todo el día")
    try checks.check("A block is deep work unless unchecked; turning it off reveals «Sin Deep work»",
        editor.draft.deep && editor.deepDetail.isHidden && { invokeMenu(editor.moreMenu(),"Deep work"); return !editor.draft.deep && !editor.deepDetail.isHidden }())
    invokeMenu(editor.moreMenu(),"Deep work")
    let repeatMenu=editor.repeatMenu()
    try checks.check("Repetición: its menu has the custom row ticked",repeatMenu.items.last?.state == .on && repeatMenu.items.filter{$0.state == .on}.count==1)
    (repeatMenu.items[2] as! PlannerMenuItem).invoke()
    try checks.check("a preset sets the rule",editor.draft.recurrence==["RRULE:FREQ=WEEKLY;BYDAY=SU"] && editor.repeatDetail.title=="Cada semana el domingo")
    editor.showCustomRepeat()
    let panel=editor.panel!
    panel.interval.text="3";panel.interval.onChange("3");panel.days[0].performClick(nil);panel.afterCount.performClick(nil);panel.count.text="4";panel.count.onChange("4")
    panel.done.performClick(nil)
    try checks.check("custom repetition: every 3 weeks Monday and Sunday, 4 times",editor.draft.recurrence==["RRULE:FREQ=WEEKLY;INTERVAL=3;BYDAY=MO,SU;COUNT=4"] && editor.panel==nil)
    (editor.repeatMenu().items[0] as! PlannerMenuItem).invoke()
    try checks.check("No se repite clears the rule and hides the detail row",editor.draft.recurrence.isEmpty && editor.repeatDetail.isHidden)
    try checks.check("esc closes the editor",editor.handleKey(key(53,window:editorWindow)) && cancelled==1)
    try checks.check("⌘↵ saves",editor.handleKey(key(36,flags:.command,window:editorWindow)) && saved.count==2)
    // «Todo el día» off restarts at the current hour; the interval is set whole so the check holds at any time of day.
    editor.start.dateValue=saturday;editor.end.dateValue=saturday.addingTimeInterval(8*3600);editor.save.performClick(nil)
    try checks.check("Guardar takes the edited interval once",saved.count==3 && saved.last?.end==saturday.addingTimeInterval(8*3600))
    editor.title.sendAction(editor.title.action,to:editor.title.target)
    try checks.check("Intro in the title saves once",saved.count==4)
    let congress=PlannerBlockDraft(id:"ev2",title:"Congreso",start:saturday,end:saturday.addingTimeInterval(26*3600),calendarID:"personal",calendars:calendars)
    let long=PlannerBlockEditor(congress,calendar:utc);long.frame=NSRect(x:0,y:0,width:1440,height:848)
    var kept:[PlannerBlockDraft]=[];long.onSave={kept.append($0)}
    let longWindow=host(long)
    long.title.stringValue="Congreso anual";long.save.performClick(nil)
    try checks.check("a timed event over two days keeps its end when only the title changes",kept.last?.end==congress.end && kept.last?.start==saturday && !long.endDate.isHidden
        && long.end.frame.minY>long.start.frame.minY && long.addTask.frame.minY>long.end.frame.maxY)
    long.endDate.dateValue=saturday.addingTimeInterval(2*86400);long.end.dateValue=saturday.addingTimeInterval(-3600);long.save.performClick(nil)
    try checks.check("…and its end date is edited apart from the start",kept.count==2 && kept.last?.start==saturday && kept.last?.end==saturday.addingTimeInterval(47*3600))
    try snapshot(long,root.appendingPathComponent("light-block-editor-days.png"));_ = longWindow
    // Minimalist block editor: time in title, duration menu, task popover + ⌫ removal, «Más opciones ⌄», Esc order.
    try checks.check("Time words at the end of a title: range, day + bare hour, «a las», explicit time; a number alone stays title",
        PlannerWhen.parse("Estudiar Danza mañana 17-18",today:saturday,calendar:utc) == PlannerWhen.Parsed(title:"Estudiar Danza",day:utc.startOfDay(for:saturday.addingTimeInterval(86400)),start:17*60,end:18*60)
        && PlannerWhen.parse("Gym vie a las 9",today:saturday,calendar:utc)?.start==9*60 && PlannerWhen.parse("Gym vie a las 9",today:saturday,calendar:utc)?.title=="Gym"
        && PlannerWhen.parse("Llamar 18:30",today:saturday,calendar:utc) == PlannerWhen.Parsed(title:"Llamar",day:nil,start:18*60+30,end:nil)
        && PlannerWhen.parse("Examen lun 10:45-12",today:saturday,calendar:utc)?.end==12*60
        && PlannerWhen.parse("Práctica 3",today:saturday,calendar:utc)==nil && PlannerWhen.parse("Repaso mañana",today:saturday,calendar:utc)?.start==nil)
    let fresh=PlannerBlockEditor(PlannerBlockDraft(title:"",start:saturday,end:saturday.addingTimeInterval(3600),calendarID:"personal",calendars:calendars),calendar:utc)
    fresh.usualCalendarID="personal";fresh.frame=NSRect(x:0,y:0,width:1440,height:848);fresh.today=saturday
    var freshSaved:[PlannerBlockDraft]=[],freshCancelled=0;fresh.onSave={freshSaved.append($0)};fresh.onCancel={freshCancelled+=1}
    let freshWindow=host(fresh)
    try checks.check("A new empty block shows only title, time/duration, Añadir tarea and footer (all details hidden)",
        [fresh.destinationDetail,fresh.repeatDetail,fresh.reminderDetail,fresh.calendarDetail,fresh.deepDetail,fresh.meetDetail].allSatisfy(\.isHidden)
        && fresh.notesScroll.isHidden && fresh.taskList.isHidden && !fresh.addTask.isHidden && !fresh.durationButton.isHidden && !fresh.moreButton.isHidden)
    fresh.title.stringValue="Estudiar Danza mañana 17-18"
    fresh.controlTextDidChange(Notification(name:NSControl.textDidChangeNotification,object:fresh.title))
    try checks.check("Typing «mañana 17-18» moves the new block there at once (the exact fields follow)",
        fresh.draft.start==utc.startOfDay(for:saturday).addingTimeInterval(86400+17*3600) && fresh.draft.end==utc.startOfDay(for:saturday).addingTimeInterval(86400+18*3600)
        && fresh.start.dateValue==fresh.draft.start && fresh.end.dateValue==fresh.draft.end && fresh.start.isHidden)
    let freshStart=fresh.draft.start
    invokeMenu(fresh.durationMenu(),"1 h 30")
    try checks.check("Choosing «1 h 30» from duration menu sets a 90-minute duration",fresh.draft.end==freshStart.addingTimeInterval(90*60) && fresh.durationButton.title=="1 h 30")
    try checks.check("⌥↓ adds 15 min and custom duration appears first in durationMenu",
        fresh.handleKey(key(125,flags:.option,window:freshWindow)) && fresh.draft.end==freshStart.addingTimeInterval(105*60)
        && fresh.durationMenu().items.first?.title=="1 h 45" && fresh.durationMenu().items.first?.state == .on)
    invokeMenu(fresh.durationMenu(),"1 h")
    try checks.check("Choosing «1 h» restores 60 minutes",fresh.draft.end==freshStart.addingTimeInterval(60*60))
    let secondTask=PlannerBlockDetail.Task(id:"todo:2",title:"Revisar notas",subtitle:"Personal · Todoist",logo:nil)
    fresh.taskChoices=[task,secondTask]
    fresh.addTask.performClick(nil)
    let picker=fresh.taskPicker!
    picker.rows[0].check.performClick(nil);picker.rows[1].check.performClick(nil)
    try checks.check("Task popover applies toggles live to the card list without reordering",
        fresh.draft.tasks.map(\.id)==["notion:arte","todo:2"] && fresh.taskList.rows.count==2)
    // Esc order: clear search -> close popover -> cancel editor.
    picker.search.stringValue="Arte";picker.filter("Arte",announce:false)
    let esc1=fresh.handleKey(key(53,window:freshWindow))
    let afterEsc1=(!picker.hasSearchText && fresh.taskPicker != nil && freshCancelled==0)
    let esc2=fresh.handleKey(key(53,window:freshWindow))
    let afterEsc2=(fresh.taskPicker == nil && freshCancelled==0)
    try checks.check("Esc clears search first, then closes the task popover without cancelling the editor",esc1 && afterEsc1 && esc2 && afterEsc2)
    // ⌫ on a focused task row removes only that task and keeps the remaining one.
    freshWindow.makeFirstResponder(fresh.taskList.rows[0])
    fresh.taskList.rows[0].keyDown(with:key(51,chars:"\u{7f}",window:freshWindow))
    try checks.check("⌫ removes only the focused task and advances focus to the next row",
        fresh.draft.tasks.map(\.id)==["todo:2"] && fresh.taskList.rows.count==1 && freshWindow.firstResponder === fresh.taskList.rows[0])
    fresh.taskList.rows[0].keyDown(with:key(51,chars:"\u{7f}",window:freshWindow))
    try checks.check("⌫ on the last task empties the list and focuses Añadir tarea",fresh.draft.tasks.isEmpty && freshWindow.firstResponder === fresh.addTask)
    (fresh.repeatMenu().items[1] as? PlannerMenuItem)?.invoke();(fresh.reminderMenu().items[3] as? PlannerMenuItem)?.invoke()
    fresh.save.performClick(nil)
    try checks.check("Guardar drops the time words from the title and hands back the repetition and the reminder",
        freshSaved.last?.title=="Estudiar Danza" && freshSaved.last?.recurrence==["RRULE:FREQ=DAILY"] && freshSaved.last?.reminderMinutes==60
        && freshSaved.last?.destination=="google")
    fresh.destinations=["google","todoist","notion"]
    let destMenu=fresh.moreMenu().items.first{$0.title=="Guardar en"}?.submenu
    try checks.check("A new block without tasks offers destinations inside «Más opciones ⌄», Google chosen",destMenu?.items.map(\.title)==["Google","Todoist","Notion"]
        && fresh.save.title=="Guardar" && fresh.destinationDetail.isHidden && fresh.lossText==nil)
    (destMenu?.items[2] as? PlannerMenuItem)?.invoke()
    try checks.check("Choosing Notion shows its detail row, names «Guardar en Notion» and says what is lost",
        fresh.draft.destination=="notion" && !fresh.destinationDetail.isHidden && fresh.destinationDetail.title=="Se guarda en Notion"
        && fresh.save.title=="Guardar en Notion"
        && fresh.lossText?.hasPrefix("Notion no guarda aviso y repetición. Se perderá al guardar aquí.")==true && !fresh.reminderDetail.isHidden && !fresh.repeatDetail.isHidden)
    (fresh.destinationMenu().items[0] as? PlannerMenuItem)?.invoke()
    try checks.check("Back to Google, nothing is lost and destination row hides again",fresh.lossText==nil && fresh.draft.destination=="google" && fresh.destinationDetail.isHidden)
    try checks.check("An existing block has no «Guardar en» submenu in «Más opciones ⌄»",editor.moreMenu().items.first{$0.title=="Guardar en"}==nil && editor.rows.title==PlannerBlockEditor.pad)
    let loop=fresh.keyLoop
    try checks.check("⇥ cycles inside the card: from «Guardar» back to title, every stop inside the sheet",
        fresh.save.nextKeyView===loop.first && loop.allSatisfy{$0.isDescendant(of:fresh.sheet)} && loop.contains{$0===fresh.title} && loop.contains{$0===fresh.moreButton})
    try snapshot(fresh,root.appendingPathComponent("light-block-editor-a.png"));_ = freshWindow
    try checks.check("editor controls named for VoiceOver",[editor.title,editor.durationButton,editor.addTask,editor.moreButton,editor.save,editor.cancel].allSatisfy{!($0.accessibilityLabel() ?? "").isEmpty})

    // Grid shortcuts and the context menu on a selected block.
    let view=PlannerView(state:state(.day));view.frame=NSRect(x:0,y:0,width:900,height:640)
    let window=host(view);view.scroll(toHour:7)
    var log:[String]=[],pasted:[Date]=[],copyMoves:[(String,Date,Date)]=[]
    view.onEdit={log.append("edit:"+$0)};view.onDuplicate={log.append("dup:"+$0)};view.onCopy={log.append("copy:"+$0)}
    view.onDelete={log.append("del:"+$0)};view.onPaste={pasted.append($0)};view.canPaste={true};view.onColor={log.append("color:\($0):\($1)")}
    view.onCopyMove={copyMoves.append(($0,$1,$2))}
    view.detail={id in id=="tutor" ? PlannerBlockDetail(id:id,title:"Tutoría Voz",when:"Lunes · 15:00 – 16:00",color:Theme.event,calendar:"Google · Universidad",editable:false) :
        id=="design" ? PlannerBlockDetail(id:id,title:"Diseño pantalla Hoy",when:"Lunes · 18:00 – 19:30",color:Theme.deep,calendar:"Google · Personal") : nil}
    let grid=view.grid
    func center(_ id:String)->NSPoint{let f=grid.itemViews[id]!.frame;return NSPoint(x:f.midX,y:f.minY+min(20,f.height/2))}
    grid.mouseDown(with:mouse(.leftMouseDown,grid,center("design")));grid.mouseUp(with:mouse(.leftMouseUp,grid,center("design")))
    try checks.check("a click selects the block and opens its card",view.selectedID=="design" && view.card?.detail.id=="design" && grid.itemViews["design"]!.selected)
    try checks.check("own blocks show edit, duplicate and delete",!view.card!.edit.isHidden && !view.card!.duplicate.isHidden && !view.card!.delete.isHidden)
    view.card!.edit.performClick(nil)
    try checks.check("the pencil edits and closes the card",log==["edit:design"] && view.card==nil)
    for (code,chars,flags,expected) in [(UInt16(14),"e",NSEvent.ModifierFlags.command,"edit:design"),(2,"d",.command,"dup:design"),(8,"c",.command,"copy:design"),(51,"\u{7f}",[],"del:design")]{
        log.removeAll()
        try checks.check("shortcut \(expected)",view.handleKey(key(code,chars:chars,flags:flags,window:window)) && log==[expected])
    }
    grid.mouseMoved(with:mouse(.mouseMoved,grid,NSPoint(x:grid.geometry.columnX(0)+200,y:grid.geometry.y(hour:21.1))))
    try checks.check("⌘V pastes at the slot under the pointer",view.handleKey(key(9,chars:"v",flags:.command,window:window)) && pasted==[at(21)])
    var changed:[(String,Date,Date)]=[];view.onChangeBlock={changed.append(($0,$1,$2))}
    try checks.check("⌥↓ adds 15 min",view.handleKey(key(125,flags:.option,window:window)) && changed.count==1 && changed[0].2==at(19.75))
    let menu=grid.contextMenu(for:grid.selectedItem)
    try checks.check("context menu as BloqueGestos 4",menu.items.filter{!$0.isSeparatorItem}.map(\.title)==["Abrir","Editar","Duplicar","Copiar","Pegar","Empezar ahora","Mover","Color","Eliminar"] &&
        menu.items.first{$0.title=="Color"}?.submenu?.items.count==12)
    (menu.items.first{$0.title=="Color"}!.submenu!.items[8] as! PlannerMenuItem).run()
    try checks.check("Color ▸ Arándano",log.last=="color:design:9")
    try checks.check("free time offers only Pegar",grid.contextMenu(for:nil).items.map(\.title)==["Pegar"])
    try checks.check("esc clears the selection",view.handleKey(key(53,window:window)) && view.selectedID==nil)
    grid.mouseDown(with:mouse(.leftMouseDown,grid,center("tutor")));grid.mouseUp(with:mouse(.leftMouseUp,grid,center("tutor")))
    try checks.check("foreign events open read-only",view.card?.detail.id=="tutor" && view.card!.edit.isHidden && view.card!.delete.isHidden && !view.card!.close.isHidden)
    try checks.check("⌫ does not delete a foreign event",!view.handleKey(key(51,chars:"\u{7f}",window:window)) && !log.contains("del:tutor"))
    try checks.check("esc closes the card",view.handleKey(key(53,window:window)) && view.card==nil)
    // ⌥ + drag leaves a copy.
    let frame=grid.itemViews["design"]!.frame,from=NSPoint(x:frame.midX,y:frame.minY+20)
    grid.mouseDown(with:NSEvent.mouseEvent(with:.leftMouseDown,location:grid.convert(from,to:nil),modifierFlags:.option,timestamp:0,windowNumber:window.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!)
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,NSPoint(x:from.x,y:from.y+grid.geometry.y(hour:1)-grid.geometry.y(hour:0))))
    try checks.check("moving keeps a dashed ghost where it was",grid.ghost?.frame==frame)
    grid.mouseUp(with:mouse(.leftMouseUp,grid,NSPoint(x:from.x,y:from.y+grid.geometry.y(hour:1)-grid.geometry.y(hour:0))))
    try checks.check("⌥ + drag reports a copy and keeps the original",copyMoves.count==1 && copyMoves[0].1==at(19) && grid.state.items.first{$0.id=="design"}?.start==at(18))
    // Repeat dialog and toast.
    var answer:PlannerScope?? = .none
    view.askScope(verb:"Mover",title:"Reunión Tienda"){answer = .some($0)}
    try checks.check("the repeat dialog names the action",view.scopeDialog?.heading=="Mover «Reunión Tienda»" && view.scopeDialog?.alert.buttons.map(\.title)==["Solo este","Este y los siguientes","Todos","Cancelar"])
    view.scopeDialog!.answer(.alertSecondButtonReturn)
    try checks.check("Este y los siguientes",answer == .some(.following) && view.scopeDialog==nil)
    view.askScope(verb:"Eliminar",title:"Reunión Tienda"){answer = .some($0)}
    try checks.check("Cancelar (esc) leaves the series as it was",view.scopeDialog?.alert.buttons.last?.keyEquivalent=="\u{1b}")
    view.scopeDialog!.answer(NSApplication.ModalResponse(rawValue:NSApplication.ModalResponse.alertFirstButtonReturn.rawValue+3))
    try checks.check("…and answers nothing",answer == .some(nil) && view.scopeDialog==nil)
    answer = .none;view.askScope(verb:"Mover",title:"Reunión",repeats:false,note:"Se avisará a 2 invitados.",button:"Mover y avisar",writes:[.this]){answer = .some($0)}
    try checks.check("one with guests has a single yes, that ↵ does not press",view.scopeDialog?.alert.buttons.map(\.title)==["Mover y avisar","Cancelar"] && view.scopeDialog?.alert.informativeText=="Se avisará a 2 invitados."
        && view.scopeDialog?.alert.buttons.map(\.keyEquivalent)==["","\u{1b}"])
    answer = .some(nil);view.askScope(verb:"Mover",title:"Reunión",writes:[.this,.following,.all],held:[.following,.all]){answer = .some($0)}
    try checks.check("what cannot be done yet is seen and cannot be chosen",view.scopeDialog?.alert.buttons.map(\.isEnabled)==[true,false,false,true] && view.scopeDialog?.writing.count==1)
    view.askScope(verb:"Eliminar",title:"Otra"){_ in}
    try checks.check("a question over another answers it «Cancelar»",answer == .some(nil) && view.scopeDialog?.heading=="Eliminar «Otra»")
    view.closeScope()

    // Fast block creation KLM improvements: `c` quick-create, ⌥↑/⌥↓ inline draft resize, ⇧+drag overlap, all-day strip.
    var quickCreates=0;view.onQuickCreate={quickCreates+=1}
    window.makeFirstResponder(grid)
    try checks.check("`c` on focused calendar triggers quick create",view.handleKey(key(8,chars:"c",window:window)) && quickCreates==1)
    view.beginQuickDraft(start:at(20),end:at(21),title:"Rápido")
    try checks.check("⌥↓ inside inline draft adds 15 min without leaving keyboard",
        view.handleKey(key(125,flags:.option,window:window)) && grid.draft?.end==at(21.25))
    try checks.check("⌥↑ inside inline draft subtracts 15 min",
        view.handleKey(key(126,flags:.option,window:window)) && grid.draft?.end==at(21))
    grid.endDraft()

    // ⇧ + drag allows creating an overlapping block directly over an existing own block.
    let overlapFrom=NSPoint(x:grid.geometry.columnX(0)+20,y:grid.geometry.y(hour:17.5))
    let overlapTo=NSPoint(x:overlapFrom.x,y:grid.geometry.y(hour:19))
    grid.mouseDown(with:NSEvent.mouseEvent(with:.leftMouseDown,location:grid.convert(overlapFrom,to:nil),modifierFlags:.shift,timestamp:0,windowNumber:window.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!)
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,overlapTo))
    grid.mouseUp(with:mouse(.leftMouseUp,grid,overlapTo))
    try checks.check("⇧+drag creates an overlapping draft without clipping at existing own blocks",grid.draft?.start==at(17.5) && grid.draft?.end==at(19))
    grid.endDraft()

    // All-day strip shows all-day events and opens their card on click.
    var withAllDay=view.state
    withAllDay.allDay=[PlannerItem(id:"allday1",kind:.block,title:"Viaje Avalon",start:at(0),end:at(24),editable:true)]
    view.update(withAllDay)
    view.layoutSubtreeIfNeeded()
    try checks.check("All-day strip displays all-day blocks above the grid",view.allDayStrip.frame.height>0 && view.allDayStrip.pills.count==1)
    withAllDay.allDay.append(PlannerItem(id:"allday2",kind:.event,title:"Feria",start:at(0),end:at(24)))
    view.update(withAllDay);view.layoutSubtreeIfNeeded()
    let strip=view.allDayStrip,opensDetail=strip.onOpen;var opened:[String]=[];strip.onOpen={opened.append($0)}
    try checks.check("⇥ stops at the strip before the hours",view.keyStops.first===strip && window.makeFirstResponder(strip))
    strip.keyDown(with:key(36,window:window));strip.keyDown(with:key(124,window:window));strip.keyDown(with:key(124,window:window));strip.keyDown(with:key(36,window:window))
    try checks.check("arrows go from one all-day event to the next and ⏎ opens it",opened==["allday1","allday2"])
    let spoken=(strip.accessibilityChildren() ?? []).compactMap{$0 as? NSAccessibilityElement}
    try checks.check("VoiceOver has each one as a button that opens it",spoken.map{$0.accessibilityLabel()}==["Viaje Avalon, todo el día","Feria, todo el día"]
        && spoken.allSatisfy{$0.accessibilityRole() == .button && !$0.accessibilityFrame().isEmpty} && spoken[1].accessibilityPerformPress() && opened.last=="allday2")
    // More than three: none is kept out without saying it.
    withAllDay.allDay+=[PlannerItem(id:"allday3",kind:.event,title:"Puente",start:at(0),end:at(24))]
    view.update(withAllDay);view.layoutSubtreeIfNeeded()
    try checks.check("three all-day events have a row each",strip.pills.map(\.title)==["Viaje Avalon","Feria","Puente"])
    let tall=strip.frame.height
    withAllDay.allDay+=[PlannerItem(id:"allday4",kind:.block,title:"Mudanza",start:at(0),end:at(24),editable:true)]
    view.update(withAllDay);view.layoutSubtreeIfNeeded()
    try checks.check("with four, the last row says how many more, in the same height",strip.pills.map(\.title)==["Viaje Avalon","Feria","+2 más"] && strip.frame.height==tall)
    try checks.check("the help tag says the whole title, and all of them in the last row",
        strip.pills.map{helpTag(strip,at:$0.rect)}==["Todo el día · Viaje Avalon","Todo el día · Feria","Todo el día · Puente · Mudanza"])
    var listed:[String]=[];let shows=strip.popUp;strip.popUp={menu,_ in listed=menu.items.map(\.title);(menu.items.last as? PlannerMenuItem)?.run()}
    _=window.makeFirstResponder(strip);strip.keyDown(with:key(125,window:window));strip.keyDown(with:key(125,window:window));strip.keyDown(with:key(36,window:window))
    try checks.check("⏎ there lists them and opens the one chosen",listed==["Puente","Mudanza"] && opened.last=="allday4")
    let overflow=(strip.accessibilityChildren() ?? []).last as? NSAccessibilityElement
    listed=[]
    try checks.check("VoiceOver hears which ones and opens the same list",overflow?.accessibilityLabel()=="2 más, todo el día: Puente, Mudanza" && overflow?.accessibilityPerformPress()==true && listed.count==2)
    try checks.check("a card of one in the list comes out of its row",strip.rect(for:"allday4")==strip.pills.last?.rect)
    strip.popUp=shows;strip.onOpen=opensDetail
    withAllDay.allDay=[];view.update(withAllDay);view.layoutSubtreeIfNeeded()
    try checks.check("with none, ⇥ goes straight to the hours",view.keyStops.first===view.grid)

    try checks.check("blocks views hidden",!window.isVisible && !editorWindow.isVisible && !NSApp.isActive)

    try blockRenders(root,checks)
}

/// The text of a help tag, asked to its owner as AppKit does: later, once the pool of the drawing has been emptied.
func helpTag(_ owner:NSView & NSViewToolTipOwner,at rect:NSRect)->String{
    autoreleasepool{owner.needsDisplay=true;owner.layoutSubtreeIfNeeded()}
    return owner.view(owner,stringForToolTip:0,point:NSPoint(x:rect.midX,y:rect.midY),userData:nil)
}

func key(_ code:UInt16,chars:String="",flags:NSEvent.ModifierFlags=[],window:NSWindow)->NSEvent{
    NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:0,windowNumber:window.windowNumber,context:nil,
        characters:chars,charactersIgnoringModifiers:chars,isARepeat:false,keyCode:code)!
}

/// Renders against shots/BloquePopover.png, BloqueEditor.png and BloqueGestos.png, light and dark.
func blockRenders(_ root:URL,_ checks:Checks)throws{
    let mandarina=Theme.googleColor("6")!
    for dark in [true]{
        let theme=dark ? "dark":"light"
        // BloquePopover: «Reunión Tienda» on Monday with Meet, guests, notes, the linked task and the reminder.
        var items=monday
        items.append(PlannerItem(id:"tienda",kind:.event,title:"Reunión Tienda",start:at(16,day:2),end:at(17,day:2),editable:true,subtitle:"Google · Meet",color:mandarina))
        var popoverState=PlannerState(mode:.threeDays,anchor:at(0),now:now,items:items,calendar:utc)
        
        let view=PlannerView(state:popoverState);view.frame=NSRect(x:0,y:0,width:1110,height:780)
        let window=host(view,dark:dark);view.scroll(toHour:8)
        view.detail={_ in var detail=PlannerBlockDetail(id:"tienda",title:"Reunión Tienda",when:"Lunes, 10 de noviembre · 16:00 – 17:00",repeats:"Cada semana el lunes",
            color:mandarina,meetURL:"https://meet.google.com/xvk-pqrs-tmn",guestsTitle:"3 invitados",guestsSummary:"2 sí · 1 pendiente",
            guests:[.init(initials:"ÓR",name:"Óscar Román",role:"· organizador",mark:"✓",accepted:true),.init(initials:"MG",name:"Marta Gris",mark:"✓",accepted:true),
                    .init(initials:"DS",name:"Diego Soto",mark:"?",accepted:false)],
            notes:"Métricas de la semana y la PR de pasarela-pago. Traer la demo del nuevo onboarding.",
            task:.init(id:"todoist:pr",title:"Revisar PR de pasarela-pago",subtitle:"Tienda · Todoist · 30 min",logo:nil),
            calendar:"Google · Personal",reminder:"aviso 10 min antes");detail.place="Calle Mayor 3, Avalon";return detail}
        view.showDetail("tienda")
        try snapshot(view,root.appendingPathComponent("\(theme)-block-popover.png"))
        let card=view.card!
        try checks.check("\(theme) popover sits beside the block, inside the calendar",card.frame.maxX<=view.grid.itemViews["tienda"]!.frame.minX && card.frame.minY>=view.scroll.frame.minY && card.frame.maxY<=view.bounds.height)
        try checks.check("\(theme) popover rows fit the card, which needs no scroll",card.rows().last.map{$0.y+$0.height<=card.body.frame.height} ?? false
            && !card.scrolls && card.frame.height==card.naturalHeight)
        try checks.check("\(theme) the card tells the place of the event",card.rows().contains{$0.row == .place} && card.placeLines==["Calle Mayor 3, Avalon"])

        // A block in progress with several tasks: the one Ángel is on marked «ahora».
        let ia=PlannerItem(id:"ia",kind:.block,title:"Trabajo con IA",start:at(13),end:at(15),depth:.deep,editable:true,subtitle:"3 tareas")
        let progressView=PlannerView(state:PlannerState(mode:.threeDays,anchor:at(0),now:now,items:monday.filter{$0.id != "call"}+[ia],calendar:utc))
        progressView.frame=NSRect(x:0,y:0,width:1110,height:780)
        let progressWindow=host(progressView,dark:dark);progressView.scroll(toHour:11)
        progressView.detail={_ in
            var detail=PlannerBlockDetail(id:"ia",title:"Trabajo con IA",when:"Lunes, 10 de noviembre · 13:00 – 15:00",color:Theme.deep,calendar:"Google · Personal")
            detail.blockTasks=[PlannerBlockTask(id:"a",title:"Revisar PR de pasarela-pago"),
                               PlannerBlockTask(id:"b",title:"Práctica 4 · Obra de teatro",active:true),
                               PlannerBlockTask(id:"c",title:"Llamar al seguro")]
            detail.closable=true
            return detail}
        progressView.showDetail("ia")
        try snapshot(progressView,root.appendingPathComponent("\(theme)-block-active-task.png"))
        try checks.check("\(theme) the active task of a block reads «ahora»; the others nothing at their right",
            progressView.card?.detail.blockTasks.map(\.trailing)==["","ahora",""]
                && progressView.card.map{card in card.rows().last.map{r in r.y+r.height<=card.body.frame.height} ?? false} == true
                && progressView.card?.listTasks.map(\.active)==[false,true,false])
        progressWindow.close()

        // BloqueEditor renders: empty new block, 3-task block, and Tutoría de Arte with repeat + notes.
        let saturday=Date(timeIntervalSince1970:1794736800)
        let calendars=[PlannerBlockDraft.CalendarChoice(id:"personal",title:"Personal",source:"Google",color:Theme.googleColor("7")!)]
        func renderEditor(_ name:String,_ draft:PlannerBlockDraft,prepare:(PlannerBlockEditor)->Void={_ in})throws->(NSView,PlannerBlockEditor,NSWindow){
            let container=NSView(frame:NSRect(x:0,y:0,width:1440,height:848))
            let behind=PlannerView(state:PlannerState(mode:.threeDays,anchor:saturday,now:saturday,items:[],calendar:utc));behind.frame=NSRect(x:318,y:0,width:1122,height:848)
            let editor=PlannerBlockEditor(draft,calendar:utc);editor.usualCalendarID="personal";editor.frame=container.bounds
            container.addSubview(behind);container.addSubview(editor)
            let w=host(container,dark:dark)
            prepare(editor);editor.layoutSubtreeIfNeeded()
            try snapshot(container,root.appendingPathComponent("\(theme)-\(name).png"))
            return (container,editor,w)
        }
        let emptyDraft=PlannerBlockDraft(title:"",start:saturday,end:saturday.addingTimeInterval(3600),calendarID:"personal",calendars:calendars)
        let (_,_,emptyWindow)=try renderEditor("block-editor-empty",emptyDraft)
        emptyWindow.close()
        let threeTasks=[
            PlannerBlockDetail.Task(id:"t1",title:"Práctica 4 · Obra de teatro",subtitle:"Universidad · Todoist",logo:nil),
            PlannerBlockDetail.Task(id:"t2",title:"Revisar PR de pasarela-pago",subtitle:"Tienda · Todoist",logo:nil),
            PlannerBlockDetail.Task(id:"t3",title:"Llamar al banco",subtitle:"Personal · Todoist",logo:nil),
        ]
        let multiDraft=PlannerBlockDraft(id:"ev-multi",title:"Bloque de mañana",start:saturday,end:saturday.addingTimeInterval(5400),calendarID:"personal",calendars:calendars,task:threeTasks.first,tasks:threeTasks)
        let (_,_,multiWindow)=try renderEditor("block-editor-tasks",multiDraft)
        multiWindow.close()
        let draft=PlannerBlockDraft(id:"ev1",title:"Tutoría de Arte",start:saturday,end:saturday.addingTimeInterval(3600),recurrence:["RRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=SU;COUNT=6"],
            calendarID:"personal",calendars:calendars,
            task:.init(id:"notion:arte",title:"Presentación de Arte",subtitle:"Universidad · Notion · 2 h",logo:nil),notes:"Llevar el índice y las dudas del capítulo 3.")
        let (container,editor,editorWindow)=try renderEditor("block-editor",draft)
        editor.showCustomRepeat();editor.layoutSubtreeIfNeeded()
        try snapshot(container,root.appendingPathComponent("\(theme)-block-editor-repeat.png"))
        try checks.check("\(theme) editor sheet and menus stay on screen",editor.sheet.frame.maxY<=container.bounds.height && (editor.panel?.frame.maxY ?? 0)<=container.bounds.height &&
            (editor.panel?.frame.maxX ?? 0)<=container.bounds.width)
        try checks.check("\(theme) custom panel last occurrence",editor.panel?.lastText=="Último: domingo, 24 de enero")

        // BloqueGestos: move, resize, inline create, toast, repeat dialog.
        var windows:[NSWindow]=[]
        func pane(_ items:[PlannerItem],from:Double)->PlannerView{
            var s=PlannerState(mode:.day,anchor:at(0),now:now,items:items,calendar:utc);
            let v=PlannerView(state:s);v.frame=NSRect(x:0,y:0,width:440,height:400);windows.append(host(v,dark:dark));v.scroll(toHour:from);return v
        }
        let organizer=PlannerItem(id:"org",kind:.block,title:"Diseño del organizador",start:at(15.5),end:at(17),depth:.deep,editable:true,source:"Deep Work")
        let pr=PlannerItem(id:"pr",kind:.block,title:"PR de pasarela-pago",start:at(17.5),end:at(18),depth:.shallow,editable:true,project:"Tienda")
        let lunch=PlannerItem(id:"lunch",kind:.event,title:"Comida",start:at(14),end:at(15),account:"Google")
        var v=pane([lunch,organizer,pr],from:14.8)
        var g=v.grid,f=g.itemViews["org"]!.frame
        g.mouseDown(with:mouse(.leftMouseDown,g,NSPoint(x:f.midX,y:f.minY+20)));g.mouseDragged(with:mouse(.leftMouseDragged,g,NSPoint(x:f.midX+10,y:f.minY+20+g.geometry.y(hour:0.5)-g.geometry.y(hour:0))))
        try snapshot(v,root.appendingPathComponent("\(theme)-block-gesture-move.png"))
        try checks.check("\(theme) move shows the new time",g.itemViews["org"]!.item.start==at(16) && g.itemViews["org"]!.lines.contains{$0.text.hasPrefix("16:00 – 17:30")})
        g.cancel()
        try checks.check("\(theme) esc puts the moved block back",g.itemViews["org"]!.frame==f && g.ghost==nil)
        v=pane([lunch,organizer,pr],from:14.8);g=v.grid;f=g.itemViews["org"]!.frame
        g.mouseDown(with:mouse(.leftMouseDown,g,NSPoint(x:f.midX,y:f.maxY-2)));g.mouseUp(with:mouse(.leftMouseUp,g,NSPoint(x:f.midX,y:f.maxY-2)))
        g.mouseDown(with:mouse(.leftMouseDown,g,NSPoint(x:f.midX,y:f.maxY-2)));g.mouseDragged(with:mouse(.leftMouseDragged,g,NSPoint(x:f.midX,y:g.geometry.y(hour:17.5))))
        v.closeDetail()
        try snapshot(v,root.appendingPathComponent("\(theme)-block-gesture-resize.png"))
        try checks.check("\(theme) resize shows its hours as they change",g.itemViews["org"]!.item.end==at(17.5) && g.itemViews["org"]!.changing)
        g.mouseUp(with:mouse(.leftMouseUp,g,NSPoint(x:f.midX,y:g.geometry.y(hour:17.5))))
        let read=PlannerItem(id:"read",kind:.block,title:"Leer 20 min",start:at(18.25),end:at(18.58),editable:true)
        let football=PlannerItem(id:"ftb",kind:.event,title:"Fútbol",start:at(19),end:at(20),account:"Google")
        v=pane([read,football],from:18.3);g=v.grid
        g.beginDraft(at(20),at(21));g.draftTitle="Llamar a mamá"
        try snapshot(v,root.appendingPathComponent("\(theme)-block-gesture-create.png"))
        let series=PlannerItem(id:"series",kind:.event,title:"Reunión Tienda",start:at(16.5),end:at(17.5),editable:true,subtitle:"16:30 – 17:30",color:mandarina)
        v=pane([series],from:14.8);v.select("series")
        v.askScope(verb:"Mover",title:"Reunión Tienda"){_ in}
        try snapshot(v,root.appendingPathComponent("\(theme)-block-gesture-repeat.png"))
        v.closeScope()
        try checks.check("\(theme) block renders hidden",!window.isVisible && !editorWindow.isVisible && windows.allSatisfy{!$0.isVisible} && !NSApp.isActive)
    }
}
