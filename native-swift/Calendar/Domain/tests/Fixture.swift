import Foundation
import Sessions
import CalendarDomain
import Contracts

final class Clock: SessionClock { var now=1792843200000.0 }
final class MemorySessions: SessionStorage {
    var archive=SessionsArchive(configuration:SessionConfiguration(),active:nil,records:[])
    func load() throws -> SessionsArchive{archive}
    func save(_ value:SessionsArchive)throws{archive=value}
}
final class MemorySettings: CalendarSettingsStorage, CalendarDeletionStorage {
    var values:[String:StoredValue]=["calendarEnabled":.bool(true),"calendarID":.string("work")]
    var queue:[StoredValue]=[],fail=false
    func load()throws->[String:StoredValue]{values}
    func apply(_ patch:SettingsPatch)throws{
        if fail{throw CocoaError(.fileWriteNoPermission)}
        for key in patch.removing{values.removeValue(forKey:key)};values.merge(patch.values){_,new in new}
    }
    func loadDeletions()throws->[StoredValue]{queue}
    func saveDeletions(_ value:[StoredValue])throws{if fail{throw CocoaError(.fileWriteNoPermission)};queue=value}
}
final class Service:CalendarService {
    var permission=CalendarPermission.fullAccess,onChange:(CalendarChange)->Void={_ in}
    var options=[CalendarOption(id:"work",title:"Trabajo"),CalendarOption(id:"shared",title:"Equipo",writable:false)]
    var events:[CalendarEvent]=[],fail=false,writes=0,reads=0
    var refusals:[CalendarRefusal]=[]
    func keepRefusal(_ id:String,for steps:[String]){if steps.isEmpty{refusals.removeAll{$0.id==id}}}
    /// Series writes as «.scope:title»; `occurrences` says the store edits one occurrence alone (Google).
    var series:[String]=[],occurrences=false
    var editsOccurrences:Bool{occurrences}
    /// What the last write was made over.
    var replaced:CalendarEvent?
    /// `signsIn`: a Google-like sign-in; `signedOut` makes reads fail as a revoked token does.
    var signsIn=false,signedOut=false
    func saveSeries(_ fields:CalendarEvent,occurrence:CalendarEvent,scope:CalendarScope)throws->CalendarEvent{
        series.append(".\(scope.rawValue):\(fields.title)");return try save(fields,replacing:occurrence)
    }
    func deleteSeries(_ occurrence:CalendarEvent,scope:CalendarScope)throws{series.append(".\(scope.rawValue):delete")}
    func requestPermission(_ completion:@escaping(CalendarPermission)->Void){permission = .fullAccess;signedOut=false;completion(permission)}
    /// The id each calendar had → the one it has now.
    var renamed:[String:String]=[:]
    func current(_ id:String)->String{renamed[id] ?? id}
    func calendars()throws->[CalendarOption]{options}
    func read(start:Date,end:Date,calendarIDs:[String])throws->[CalendarEvent]{
        reads += 1;if fail{throw CocoaError(.fileReadUnknown)};if signedOut{throw CalendarFailure.permission}
        return events.filter{calendarIDs.contains($0.calendarID) && CalendarDates.parse($0.end)!>start && CalendarDates.parse($0.start)!<end}
    }
    func save(_ fields:CalendarEvent,replacing expected:CalendarEvent?)throws->CalendarEvent{
        if fail{throw CocoaError(.fileWriteUnknown)}
        guard options.contains(where:{$0.id==fields.calendarID}) else{throw CalendarFailure.unavailable("no está ese calendario")}
        replaced=expected
        var value=fields
        if let expected {
            guard let index=events.firstIndex(where:{$0.occurrenceKey==expected.occurrenceKey}),events[index].fingerprint==expected.fingerprint else{throw CalendarFailure.conflict("conflicto")}
            value.eventID=events[index].eventID;value.originalStart=events[index].originalStart;events[index]=value
        }else{value.eventID="event-\(writes)";value.originalStart=value.start;events.append(value)}
        writes += 1;return value
    }
    func delete(_ expected:CalendarEvent)throws{
        if fail{throw CocoaError(.fileWriteUnknown)}
        guard let index=events.firstIndex(where:{$0.occurrenceKey==expected.occurrenceKey}),events[index].fingerprint==expected.fingerprint else{throw CalendarFailure.conflict("conflicto")}
        events.remove(at:index);writes += 1
    }
}
final class Checks {
    var values:[[String:Any]]=[]
    func check(_ name:String,_ result:@autoclosure()throws->Bool)throws{
        advanced(); let value=try result();values.append(["name":name,"passed":value]);if !value{throw NSError(domain:name,code:1)}
    }
    func rejects(_ name:String,_ work:()throws->Void)throws{
        var rejected=false;do{try work()}catch{rejected=true};try check(name,rejected)
    }
}
func event(_ title:String="Escribir el ensayo",offset:Double=0,minutes:Double=90)->CalendarEvent{
    var value=CalendarEvent(eventID:"essay",calendarID:"work",title:title,
        start:CalendarDates.text(Date(timeIntervalSince1970:1792843200+offset)),end:CalendarDates.text(Date(timeIntervalSince1970:1792843200+offset+minutes*60)))
    value.originalStart=value.start;return value
}
func controller(_ storage:MemorySettings,_ service:Service,_ sessions:any SessionsAPI,_ clock:Clock)throws->CalendarController{
    try CalendarController(storage:storage,deletions:storage,service:service,reading:sessions,metadata:sessions,clock:{Date(timeIntervalSince1970:clock.now/1000)})
}

func reconcileSessions(_ calendar:CalendarController,_ reading:any SessionsReading)throws{
    let records=reading.records()+(reading.snapshot().active.map{[$0]} ?? [])
    let intents=records.flatMap{record in (record.segments ?? []).enumerated().compactMap{index,segment -> CalendarSessionIntent? in
        guard segment.removed != true else{return nil}
        return CalendarSessionIntent(sessionID:record.id,segmentIndex:index,objective:record.objective,start:segment.start,end:segment.end,elapsedMs:segment.elapsedMs)
    }}
    try calendar.reconcile(intents)
}
