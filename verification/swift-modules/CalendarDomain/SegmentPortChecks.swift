import Foundation
import Sessions
import CalendarDomain

func segmentPortChecks(_ checks:Checks)throws{
    let settings=MemorySettings(),service=Service(),clock=Clock(),sessions=try makeSessions(storage:MemorySessions(),clock:Clock(),identify:{"port"})
    let port=SegmentPort()
    let calendar=try CalendarController(storage:settings,deletions:settings,service:service,reading:sessions,metadata:sessions,segmentEditing:port)
    try sessions.start(objective:"Owned by Session");try sessions.pause()
    let entry=calendar.segments[0]
    try calendar.editSegment(entry,title:"Edited",start:entry.event.start,end:entry.event.end)
    try checks.check("Segment edit forwards complete intent and optimistic version",port.last == ["port","0","Edited",entry.event.start,entry.event.end,entry.version])
    try calendar.undo();try checks.check("Segment undo routes to history command",port.undos==1 && !calendar.canUndo)
    try calendar.editSegment(entry,title:"",start:"",end:"",deleting:true)
    try checks.check("Segment delete forwards ID index and version",port.last == ["port","0",entry.version])
    try sessions.resume()
    try checks.rejects("Running segment cannot be edited through calendar"){try calendar.editSegment(calendar.segments[0],title:"",start:"",end:"")}
    try checks.check("Calendar never writes session interval",sessions.snapshot().active?.objective=="Owned by Session")
}
final class SegmentPort:CalendarSegmentEditing{
    var last:[String]=[],undos=0
    func edit(sessionID:String,index:Int,title:String,start:String,end:String,expectedVersion:String)throws{last=[sessionID,String(index),title,start,end,expectedVersion]}
    func delete(sessionID:String,index:Int,expectedVersion:String)throws{last=[sessionID,String(index),expectedVersion]}
    func undo()throws{undos += 1}
}
