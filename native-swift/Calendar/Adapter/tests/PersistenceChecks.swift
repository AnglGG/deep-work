import Foundation
import Infrastructure
import Sessions
import Contracts

func persistenceChecks(_ root:URL,_ checks:Checks)throws{
    let directory=root.appendingPathComponent("document");try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
    let text="""
    {"version":1,"settings":{"minutes":45,"calendarID":"work","calendarEnabled":true,"unknown":42},"sessions":[],"active":null,"calendarDeletions":[{"id":"legacy","unknown":7}],"opaque":{"keep":true}}
    """
    try Data(text.utf8).write(to:directory.appendingPathComponent("state.json"))
    let document=CompatibleDocument.open(directory:directory),queue=document.calendarDeletions()
    let sessions=try makeSessions(storage:document.sessions(),clock:Clock(),identify:{"persisted"})
    try sessions.start(objective:"Preserve")
    try document.calendarSettings().apply(SettingsPatch(["calendarVisibleIDs":.array([]),"calendarPlans":.object(["plan":.object(["priority":.bool(true)])])]))
    try queue.saveDeletions(queue.loadDeletions()+[.object(["id":.string("new")])])
    try sessions.pause();try sessions.finish()
    try document.soundSettings().apply(SettingsPatch(["volume":.integer(17)]))
    let values=try queue.loadDeletions()
    try checks.check("Queue interleaves Sessions and settings",values.count==2 && values[0].objectValue?["unknown"] == .integer(7) && sessions.records().count==1)
    let state=directory.appendingPathComponent("state.json"),backup=directory.appendingPathComponent("confirmed.json")
    let before=try Data(contentsOf:state)
    try FileManager.default.moveItem(at:state,to:backup);try FileManager.default.createDirectory(at:state,withIntermediateDirectories:false)
    try checks.rejects("Blocked queue write propagates"){try queue.saveDeletions([])}
    try checks.check("Queue failed write preserves acknowledged memory",try queue.loadDeletions()==values)
    try FileManager.default.removeItem(at:state);try FileManager.default.moveItem(at:backup,to:state)
    try checks.check("Queue failure preserves disk bytes",try Data(contentsOf:state)==before)
    try document.calendarSettings().apply(SettingsPatch(["calendarEnabled":.bool(false)]))
    try queue.saveDeletions(values+[.string("retry")])
    try checks.check("Queue retry merges latest independent settings",try queue.loadDeletions().count==3 && document.calendarSettings().load()["calendarEnabled"] == .bool(false))
    let raw=try JSONSerialization.jsonObject(with:Data(contentsOf:state)) as! [String:Any]
    try checks.check("Unknown envelope and settings preserved",(raw["opaque"] as? [String:Bool])?["keep"]==true && (raw["settings"] as? [String:Any])?["unknown"] as? Int==42)
    let child=Process();child.executableURL=URL(fileURLWithPath:CommandLine.arguments[0]);child.arguments=[root.path,"--restore"]
    try child.run();child.waitUntilExit();try checks.check("Separate process restores queue/session/settings",child.terminationStatus==0)
}
extension StoredValue{var objectValue:[String:StoredValue]?{if case .object(let v)=self{return v};return nil}}
