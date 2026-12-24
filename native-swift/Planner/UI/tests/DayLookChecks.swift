import AppKit
@testable import PlannerUI

/// A morning of short blocks one after another, as it is and with taller hours.
func dayLookChecks(_ root:URL,_ checks:Checks)throws{
    let folder=root.appendingPathComponent("dia");try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    func block(_ id:String,_ title:String,_ a:Double,_ b:Double,done:Bool=false)->PlannerItem{
        PlannerItem(id:id,kind:.block,title:title,start:at(a),end:at(b),depth:.deep,editable:true,session:done ? span(a,b):nil,realMinutes:done ? Int((b-a)*60):0,source:"Lista",project:"Personal")
    }
    var running=block("r","Preparar los pedidos",9.25,10);running.active=true;running.session=span(9.25,9.68);running.countdown = .running(until:at(10))
    let items=[block("a","Buenos días",8.5,8.75,done:true),block("b","Rutina de la mañana",8.75,9.25,done:true),running,block("c","Correos",10,10.5),block("d","Llamar al gestor",10.5,10.75),block("e","Revisar fotos del otoño",11,12),
        PlannerItem(id:"f",kind:.event,title:"Clase de Historia de la Moda",start:at(12.5),end:at(14),account:"Universidad"),block("g","Práctica 4 de Danza",16,18),block("h","Plan de mañana",18,18.5)]
    for airy in [false,true]{
        PlannerGeometry.airy=airy
        let view=PlannerView(state:PlannerState(mode:.day,anchor:at(0),now:at(9.68),items:items,calendar:utc));view.frame=NSRect(x:0,y:0,width:900,height:720);let window=host(view)
        view.scrollToOpening();try snapshot(view,folder.appendingPathComponent(airy ? "aire.png":"ahora.png"));window.close()
    }
    PlannerGeometry.airy=false
}
