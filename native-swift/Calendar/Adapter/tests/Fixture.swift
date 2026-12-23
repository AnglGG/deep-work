import Infrastructure
import Foundation
import CalendarAdapter
import CalendarDomain
import Sessions

final class Clock:SessionClock{var now=1792843200000.0}
final class Checks{
    var values:[[String:Any]]=[]
    func check(_ name:String,_ result:@autoclosure()throws->Bool)throws{
        advanced(name); let value=try result();values.append(["name":name,"passed":value,"part":currentPart]);if !value{throw NSError(domain:name,code:1)}
    }
    func rejects(_ name:String,_ work:()throws->Void)throws{
        var rejected=false;do{try work()}catch{rejected=true};try check(name,rejected)
    }
}
final class Backend:CalendarBackend{
    var onChange:()->Void={}
    var events:[CalendarEvent]=[],calls=0
    func calendars()throws->[CalendarOption]{[CalendarOption(id:"work",title:"Trabajo")]}
    func read(start:Date,end:Date,calendarIDs:[String])throws->[CalendarEvent]{
        calls += 1;return events.filter{calendarIDs.contains($0.calendarID) && CalendarDates.parse($0.start)!<end && CalendarDates.parse($0.end)!>start}
    }
    func save(_ value:CalendarEvent,replacing expected:CalendarEvent?)throws->CalendarEvent{
        var value=value;value.eventID=expected?.eventID ?? UUID().uuidString
        value.originalStart=expected?.originalStart ?? value.start
        if let expected{events.removeAll{$0.occurrenceKey==expected.occurrenceKey}};events.append(value);return value
    }
    func delete(_ value:CalendarEvent)throws{events.removeAll{$0.occurrenceKey==value.occurrenceKey}}
}

func makeCalendarController(directory: URL, service: any CalendarService, reading: any SessionsReading,
                            metadata: any SessionCalendarMetadata, clock: @escaping () -> Date = Date.init) throws -> CalendarController {
    let document = CompatibleDocument.open(directory: directory)
    return try CalendarController(storage: document.calendarSettings(), deletions: document.calendarDeletions(),
        service: service, reading: reading, metadata: metadata, clock: clock)
}
