import Foundation
import Sessions
import CalendarDomain

func visualRecords(_ first:CalendarEvent,_ second:CalendarEvent)throws->[SessionRecord]{
    try [(first,900.0,5400.0,4500000.0),(second,600,2700,2100000)].map{plan,start,end,elapsed in
        let date=CalendarDates.parse(plan.start)!,a=CalendarDates.text(date.addingTimeInterval(start)),b=CalendarDates.text(date.addingTimeInterval(end))
        let raw:[String:Any]=["id":plan.eventID+"-session","objective":plan.title,"kind":"deep","mode":"timer",
            "targetMs":5400000,"elapsedMs":elapsed,"startedAt":a,"endedAt":b,"phase":"finished","audioPaused":false,
            "segments":[["start":a,"end":b,"elapsedMs":elapsed]],
            "calendarSync":["values":["plannedEvent":try JSONSerialization.jsonObject(with:JSONEncoder().encode(plan))]]]
        return try JSONDecoder().decode(SessionRecord.self,from:JSONSerialization.data(withJSONObject:raw))
    }
}
