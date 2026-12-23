import AppKit
@testable import PlannerUI

final class Checks{
    var values:[[String:Any]]=[],failed=0
    func check(_ name:String,_ result:@autoclosure()throws->Bool)throws{
        advanced(name); let value=try result();values.append(["name":name,"passed":value])
        // CHECKS_KEEP_GOING lists every failure of a run instead of stopping at the first one.
        if !value{if ProcessInfo.processInfo.environment["CHECKS_KEEP_GOING"]==nil{throw NSError(domain:name,code:1)};failed+=1;fputs("✗ "+name+"\n",stderr)}
    }
}

var utc:Calendar={var calendar=Calendar(identifier:.gregorian);calendar.timeZone=TimeZone(identifier:"UTC")!;calendar.firstWeekday=2;return calendar}()
/// Monday 2026-11-09 00:00 UTC plus hours, on `day` days later.
func at(_ hours:Double,day:Int=0)->Date{Date(timeIntervalSince1970:1794182400+Double(day)*86400+hours*3600)}
func span(_ a:Double,_ b:Double,day:Int=0)->DateInterval{DateInterval(start:at(a,day:day),end:at(b,day:day))}
let now=at(13.5)

let sem=PlannerItem(id:"sem",kind:.block,title:"Estudiar SEM · ejercicios del tema 4",start:at(9),end:at(11),depth:.deep,editable:true,
    session:span(9,10+55/60.0),realMinutes:100,taskID:"todoist:1",source:"Todoist",project:"Universidad")
let mail=PlannerItem(id:"mail",kind:.block,title:"Correo y facturas",start:at(11.25),end:at(12),depth:.shallow,editable:true,
    session:span(11.25,12+25/60.0),realMinutes:60,taskID:"notion:2",source:"Notion Budgy",project:"Budgy")
let paper=PlannerItem(id:"paper",kind:.block,title:"Leer paper de atención",start:at(7.5),end:at(9),depth:.deep,editable:true,
    taskID:"todoist:3",source:"Todoist",project:"Universidad")
let call=PlannerItem(id:"call",kind:.session,title:"Llamada con Budgy",start:at(12+40/60.0),end:at(13+5/60.0),depth:.shallow,realMinutes:25)
let meeting=PlannerItem(id:"meeting",kind:.event,title:"Reunión CutMax",start:at(9.5),end:at(10),account:"CutMax")
let tutor=PlannerItem(id:"tutor",kind:.event,title:"Tutoría SEM",start:at(15),end:at(16),account:"Universidad")
let design=PlannerItem(id:"design",kind:.block,title:"Diseño pantalla Hoy",start:at(18),end:at(19.5),depth:.deep,editable:true,taskID:"notion:4",source:"Notion",project:"Deep Work")

func weekItems()->[PlannerItem]{
    var items:[PlannerItem]=[]
    for day in 1..<7{
        items.append(PlannerItem(id:"b\(day)",kind:.block,title:day%2==0 ? "Memoria TFG":"Landing CutMax",start:at(9,day:day),end:at(11,day:day),depth:.deep,editable:true,source:"Todoist",project:"CutMax"))
        items.append(PlannerItem(id:"e\(day)",kind:.event,title:"Clase",start:at(12,day:day),end:at(13.5,day:day),account:day%2==0 ? "Universidad":"Personal"))
        items.append(PlannerItem(id:"s\(day)",kind:.block,title:"Revisar PRs",start:at(15,day:day),end:at(16,day:day),depth:.shallow,editable:true))
    }
    return items
}
let monday:[PlannerItem]=[sem,mail,paper,call,meeting,tutor,design]
func state(_ mode:PlannerMode,items:[PlannerItem]=monday+weekItems())->PlannerState{
    PlannerState(mode:mode,anchor:at(0),now:now,items:items,calendar:utc)
}
func host(_ view:NSView,dark:Bool=true)->NSWindow{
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
