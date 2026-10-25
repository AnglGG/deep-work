import AppKit

// Session hosts this surface and maps PreparedCalendarStart to its prepared commands.
public final class CalendarPreparationView:NSView {
    let controller:CalendarController,style:CalendarStyle
    let onDuration:(Int)->Void,onStart:(PreparedCalendarStart)throws->Void
    public var onPresentationChange: (() -> Void)?
    var inline = false
    var previousMinutes: Int?, previousDisplayMinutes: Int?, previousDetached = false
    var moveCandidate:CalendarEvent?,moveTarget:Date?
    var controls:[CalendarButton]=[],confirmMove=false,message=""
    public override var isFlipped:Bool{true}
    public init(controller:CalendarController,dark:Bool=false,onDuration:@escaping(Int)->Void,
                onStart:@escaping(PreparedCalendarStart)throws->Void) {
        self.controller=controller;style=CalendarStyle(dark:dark);self.onDuration=onDuration;self.onStart=onStart
        super.init(frame:NSRect(x:0,y:0,width:340,height:150))
        for (title,action) in [("Empezar bloque",0),("Descartar",1),("Duración libre",2),("Ajustar",3),("Mover siguiente",4),("Deshacer",5)] {
            let button=CalendarButton(title){[weak self] in self?.act(action)};button.style=style;controls.append(button);addSubview(button)
        }
        controls[0].emphasized=true;controls[1].title="×"
        for index in [1,2,3,4,5]{controls[index].plain=true}
        render()
    }
    required init?(coder:NSCoder){fatalError()}
    public func render(){
        let overlap = controller.overlappingEvent(minutes:controller.durationMinutes)
        let adjusted = overlap.flatMap { controller.adjustedMinutes(before:$0) }
        controls[0].isEnabled=controller.preparedEvent != nil && !controller.isSessionActive
        controls[3].isHidden=adjusted == nil && previousMinutes == nil
        controls[4].isHidden=overlap?.ownedWithoutGuests != true
        if let adjusted { controls[3].title="Usar \(adjusted) min" }
        if previousMinutes != nil { controls[3].title = "Volver a \(previousDisplayMinutes ?? previousMinutes!) min" }
        controls[5].isHidden = !controller.canUndoOverlap
        if inline {
            for index in [0,2] { controls[index].isHidden = true }
            controls[1].isHidden = controller.preparedEvent == nil
            controls[3].isHidden = true
            controls[4].isHidden = true
        }
        needsLayout=true;needsDisplay=true
    }
    func act(_ action:Int){
        guard !inline || ![3,4].contains(action) else { return }
        if action != 4 {message="";confirmMove=false;moveCandidate=nil;moveTarget=nil;controls[4].title="Mover siguiente"}
        do{
            switch action {
            case 0:if let event=controller.preparedEvent{try onStart(controller.prepareStart(event))}
            case 1:controller.dismissPreparation()
            case 2:controller.detachDuration()
            case 3:
                if let previousMinutes { self.previousMinutes = nil; onDuration(previousMinutes); if !previousDetached { controller.restorePreparedDuration() } }
                else if let event=controller.overlappingEvent(minutes:controller.durationMinutes),let minutes=controller.adjustedMinutes(before:event){previousMinutes=controller.durationMinutes; previousDetached=controller.durationDetached
                    previousDisplayMinutes = !previousDetached ? controller.preparedEvent.flatMap { controller.plannedMinutes($0) } ?? previousMinutes : previousMinutes
                    message = adjustmentContext(event)
                    onDuration(minutes)}
            case 4:
                if !confirmMove,let event=controller.overlappingEvent(minutes:controller.durationMinutes){
                    moveCandidate=event;moveTarget=controller.followingStart(minutes:controller.durationMinutes)
                    confirmMove=true;controls[4].title="Confirmar mover";let format=DateFormatter();format.dateFormat="HH:mm"
                    message="Mover a "+format.string(from:moveTarget!)+" · solo esta ocurrencia."
                }
                else if let event=moveCandidate,let target=moveTarget{try controller.moveFollowing(event,to:target,confirmed:true);confirmMove=false;moveCandidate=nil;moveTarget=nil;controls[4].title="Mover siguiente";message="Evento movido."}
            case 5:try controller.undoMoveFollowing()
            default:break
            }
        }catch{message=error.localizedDescription}
        render(); onPresentationChange?()
    }
    public override func layout(){
        super.layout();if inline { layoutInline(); return };let width=bounds.width
        controls[0].frame=NSRect(x:0,y:88,width:width,height:42)
        controls[1].frame=NSRect(x:width-28,y:0,width:28,height:28)
        controls[2].frame=NSRect(x:0,y:32,width:110,height:24)
        controls[3].frame=NSRect(x:0,y:58,width:110,height:24)
        controls[4].frame=NSRect(x:114,y:58,width:width-114,height:24)
        controls[5].frame=NSRect(x:width-90,y:32,width:90,height:24)
    }

    public override func draw(_ dirtyRect:NSRect){
        if inline { drawInline(); return }
        style.soft.setFill();NSBezierPath(roundedRect:NSRect(x:0,y:0,width:bounds.width,height:28),xRadius:8,yRadius:8).fill()
        let format=DateFormatter();format.dateFormat="HH:mm"
        let end=controller.preparedEvent.flatMap{CalendarDates.parse($0.end)}.map(format.string) ?? "—"
        style.text("🎯 Bloque del calendario · hasta "+end,in:NSRect(x:12,y:6,width:bounds.width-46,height:18),size:11)
        if let next=controller.overlappingEvent(minutes:controller.durationMinutes) {
            let time=CalendarDates.parse(next.start).map(format.string) ?? ""
            style.text(next.title+" · "+time,in:NSRect(x:116,y:36,width:bounds.width-116,height:18),size:11,color:style.muted)
        }
        style.text(message.isEmpty ? controller.queryText(controller.upcoming):message,in:NSRect(x:0,y:134,width:bounds.width,height:16),size:11,color:style.muted)
    }
}
