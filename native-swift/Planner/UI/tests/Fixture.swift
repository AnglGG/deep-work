import AppKit
@testable import PlannerUI

final class Checks{
    var values:[[String:Any]]=[]
    func check(_ name:String,_ result:@autoclosure()throws->Bool)throws{
        let value=try result();values.append(["name":name,"passed":value]);if !value{throw NSError(domain:name,code:1)}
    }
}

var utc:Calendar={var calendar=Calendar(identifier:.gregorian);calendar.timeZone=TimeZone(identifier:"UTC")!;calendar.firstWeekday=2;return calendar}()
/// Monday 2026-11-09 00:00 UTC plus hours, on `day` days later.
func at(_ hours:Double,day:Int=0)->Date{Date(timeIntervalSince1970:1794182400+Double(day)*86400+hours*3600)}
func span(_ a:Double,_ b:Double,day:Int=0)->DateInterval{DateInterval(start:at(a,day:day),end:at(b,day:day))}
let now=at(13.5)

let sem=PlannerItem(id:"sem",kind:.block,title:"Estudiar SEM · ejercicios del tema 4",start:at(9),end:at(11),depth:.deep,editable:true,
    session:span(9,10+55/60.0),iPhone:[span(9+40/60.0,9+55/60.0)],realMinutes:100,iPhoneMinutes:15,taskID:"todoist:1",source:"Todoist",project:"Universidad")
let mail=PlannerItem(id:"mail",kind:.block,title:"Correo y facturas",start:at(11.25),end:at(12),depth:.shallow,editable:true,
    session:span(11.25,12+25/60.0),iPhone:[span(12+5/60.0,12.25)],realMinutes:60,iPhoneMinutes:10,taskID:"notion:2",source:"Notion Budgy",project:"Budgy")
let paper=PlannerItem(id:"paper",kind:.block,title:"Leer paper de atención",start:at(7.5),end:at(9),depth:.deep,editable:true,
    iPhone:[span(7.6,9)],iPhoneMinutes:84,taskID:"todoist:3",source:"Todoist",project:"Universidad")
let call=PlannerItem(id:"call",kind:.session,title:"Llamada con Budgy",start:at(12+40/60.0),end:at(13+5/60.0),depth:.shallow,realMinutes:25)
let meeting=PlannerItem(id:"meeting",kind:.event,title:"Reunión CutMax",start:at(9.5),end:at(10),account:"CutMax")
let tutor=PlannerItem(id:"tutor",kind:.event,title:"Tutoría SEM",start:at(15),end:at(16),account:"Universidad")
let gym=PlannerItem(id:"gym",kind:.routine,title:"Gimnasio",start:at(8),end:at(8.25),editable:true,done:true,streak:5)
let meditate=PlannerItem(id:"meditate",kind:.routine,title:"Meditar",start:at(20),end:at(20+10/60.0),editable:true)
let proposal=PlannerItem(id:"proposal",kind:.proposal,title:"Preparar entrega SEM",start:at(16.5),end:at(18),depth:.deep)
let design=PlannerItem(id:"design",kind:.block,title:"Diseño pantalla Hoy",start:at(18),end:at(19.5),depth:.deep,editable:true,taskID:"notion:4",source:"Notion",project:"Deep Work")

func weekItems()->[PlannerItem]{
    var items:[PlannerItem]=[]
    for day in 1..<7{
        items.append(PlannerItem(id:"b\(day)",kind:.block,title:day%2==0 ? "Memoria TFG":"Landing CutMax",start:at(9,day:day),end:at(11,day:day),depth:.deep,editable:true,source:"Todoist",project:"CutMax"))
        items.append(PlannerItem(id:"e\(day)",kind:.event,title:"Clase",start:at(12,day:day),end:at(13.5,day:day),account:day%2==0 ? "Universidad":"Personal"))
        items.append(PlannerItem(id:"s\(day)",kind:.block,title:"Revisar PRs",start:at(15,day:day),end:at(16,day:day),depth:.shallow,editable:true))
        items.append(PlannerItem(id:"r\(day)",kind:.routine,title:"Gimnasio",start:at(8,day:day),end:at(8.25,day:day),editable:true))
    }
    return items
}
let monday:[PlannerItem]=[sem,mail,paper,call,meeting,tutor,gym,meditate,proposal,design]
let review=PlannerReview(
    week:.init(deepPlanned:15*60,deepReal:12*60+30,tasksDone:14,iPhone:3*60+10,routinesDone:5,routinesTotal:7,
        projects:[.init(name:"Universidad",source:"Todoist",minutes:6*60+10,agentMinutes:60),.init(name:"Budgy",source:"Notion Budgy",minutes:4*60+20,agentMinutes:5*60+40),
                  .init(name:"CutMax",source:"Todoist",minutes:2*60),.init(name:"Varios proyectos",minutes:50,mixed:true)],
        you:13*60+20,agents:6*60+40,waited:2*60+5,waitNote:"Sobre todo el miércoles.",
        strip:[.init(name:"Universidad",you:[[0.1...0.25],[],[0.3...0.4],[],[],[],[]],agents:[[0.2...0.3],[],[],[],[],[],[]]),
               .init(name:"Budgy",you:[[],[0.5...0.6],[],[0.1...0.2],[],[],[]],agents:[[],[0.45...0.8],[0.2...0.7],[],[0.3...0.4],[],[]])],
        days:["L","M","X","J","V","S","D"]),
    month:.init(deepPlanned:60*60,deepReal:41*60+15,tasksDone:52,iPhone:13*60+40,routinesDone:21,routinesTotal:30,
        projects:[.init(name:"Universidad",source:"Todoist",minutes:20*60),.init(name:"CutMax",source:"Todoist",minutes:12*60)]),
    comment:"Lo profundo rinde más antes de las 12: el martes y el jueves los bloques de tarde se quedaron a la mitad.")
func state(_ mode:PlannerMode,items:[PlannerItem]=monday+weekItems(),risk:PlannerRisk?=PlannerRisk(tasks:["Entrega práctica 3 de SEM"]))->PlannerState{
    PlannerState(mode:mode,anchor:at(0),now:now,items:items,risk:risk,review:review,calendar:utc)
}
func host(_ view:NSView,dark:Bool=false)->NSWindow{
    let window=NSWindow(contentRect:view.bounds,styleMask:.borderless,backing:.buffered,defer:false)
    window.isReleasedWhenClosed=false;window.appearance=NSAppearance(named:dark ? .darkAqua:.aqua);window.contentView=view;view.layoutSubtreeIfNeeded()
    return window
}
func snapshot(_ view:NSView,_ url:URL)throws{
    view.layoutSubtreeIfNeeded()
    let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(view.bounds.width*2),pixelsHigh:Int(view.bounds.height*2),
        bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    bitmap.size=view.bounds.size;view.cacheDisplay(in:view.bounds,to:bitmap)
    try bitmap.representation(using:.png,properties:[:])!.write(to:url)
}
func mouse(_ type:NSEvent.EventType,_ view:NSView,_ point:NSPoint,clicks:Int=1)->NSEvent{
    NSEvent.mouseEvent(with:type,location:view.convert(point,to:nil),modifierFlags:[],timestamp:0,windowNumber:view.window!.windowNumber,
        context:nil,eventNumber:0,clickCount:clicks,pressure:type == .leftMouseUp ? 0:1)!
}
