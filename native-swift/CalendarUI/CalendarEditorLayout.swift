import AppKit

extension CalendarEditor {
    override func layout() {
        super.layout(); let w = bounds.width
        title.frame = NSRect(x:18,y:46,width:w-36,height:26)
        start.frame = NSRect(x:18,y:88,width:w-36,height:26)
        end.frame = NSRect(x:18,y:132,width:w-36,height:26)
        kind.frame = NSRect(x:18,y:170,width:w-36,height:26)
        expectation.frame = NSRect(x:18,y:204,width:w-36,height:26)
        priority.frame = NSRect(x:18,y:236,width:w-36,height:24)
        outcome.frame = NSRect(x:18,y:266,width:w-36,height:26)
        effective.frame = NSRect(x:18,y:218,width:w-36,height:26)
        for (index,button) in controls.enumerated() {
            button.frame = NSRect(x:18+CGFloat(index%2)*(w-36)/2,y:bounds.height-70+CGFloat(index/2)*32,width:(w-44)/2,height:28)
        }
    }
    override func draw(_ dirtyRect:NSRect) {
        guard let screen else { return }; let style=screen.style
        style.background.setFill(); NSBezierPath(roundedRect:bounds,xRadius:12,yRadius:12).fill()
        style.line.setStroke(); NSBezierPath(roundedRect:bounds.insetBy(dx:0.5,dy:0.5),xRadius:12,yRadius:12).stroke()
        style.text(manual ? "Registrar trabajo":event == nil ? "Nuevo bloque":"Detalle del bloque",in:NSRect(x:18,y:12,width:bounds.width-36,height:24),size:17,weight:.medium)
        for (label,y) in [("Título",30.0),("Inicio",72),("Final",116)] {
            style.text(label,in:NSRect(x:18,y:y,width:100,height:17),size:11,color:style.muted)
        }
        if manual {
            let interval = end.dateValue.timeIntervalSince(start.dateValue)/60
            style.text("Tiempo efectivo · minutos (intervalo \(Int(interval)) min)",in:NSRect(x:18,y:200,width:bounds.width-36,height:17),size:11,color:style.muted)
        }
        var context = message
        if context.isEmpty, let segment = screen.selectedSegment { context = CalendarFormat.duration(segment.elapsedMs)+" efectivos · "+(segment.kind == "shallow" ? "Superficial":"Profundo")+(segment.source == "manual" ? " · Manual":"")
            if let key = segment.plannedKey, let plan = screen.plansByKey[key] { context += " · Previsto: "+plan.event.title } }
        if context.isEmpty, let event, let plan = screen.displayedPlans.first(where:{$0.key == event.planKey}) {
            context = plan.elapsedMs > 0 ? "Realizado · "+CalendarFormat.duration(plan.elapsedMs)+" efectivos vinculados" : "Sin tiempo registrado · resultado opcional"
        }
        if (context.isEmpty || context == "Sin tiempo registrado · resultado opcional"), let event, (CalendarDates.parse(event.start) ?? .distantPast) > screen.presentationNow(),
           let minutes = screen.controller.plannedMinutes(event) { context = "Inicio anticipado · \(minutes) min · plan intacto" }
        style.text(context,in:NSRect(x:18,y:298,width:bounds.width-36,height:max(28,bounds.height-370)),size:11,color:style.muted,wrap:true)
    }
}
