import Foundation
import CalendarDomain

func meetingChecks(_ checks:Checks)throws{
    func event(_ id:String,_ start:Double=16,_ end:Double=17)->CalendarEvent{
        func at(_ hour:Double)->String{ISO8601DateFormatter().string(from:day.addingTimeInterval(hour*3600))}
        return CalendarEvent(eventID:id,calendarID:"c",title:id,start:at(start),end:at(end))
    }
    func link(_ change:(inout CalendarEvent)->Void)->String?{var value=event("a");change(&value);return CalendarMeeting.link(value)?.absoluteString}
    try checks.check("Join: Google's own link wins over one in the notes",
        link{$0.meetURL="https://meet.google.com/abc-defg-hij";$0.notes="https://zoom.us/j/1"}=="https://meet.google.com/abc-defg-hij")
    try checks.check("Join: Zoom, Teams and Meet rooms are found in the place, the url and Google's HTML notes",
        link{$0.location="Zoom:https://us02web.zoom.us/j/123?pwd=x."}=="https://us02web.zoom.us/j/123?pwd=x"
        && link{$0.url="https://teams.microsoft.com/l/meetup-join/19%3ameeting"}=="https://teams.microsoft.com/l/meetup-join/19%3ameeting"
        && link{$0.notes="<p>Ayuda https://support.zoom.us/hc <a href=\"https://zoom.us/j/9?a=1&amp;b=2\">Entrar</a></p>"}=="https://zoom.us/j/9?a=1&b=2")
    for other in ["https://meet.google.com.evil.com/abc","https://evil.com/meet.google.com/abc","https://meet.google.com@evil.com/abc","https://notzoom.us/j/1",
                  "http://zoom.us/j/1","https://zoom.us/pricing","https://meet.google.com/","Sala 3"]{
        try checks.check("Join: \(other) is no meeting",link{$0.location=other}==nil)
    }
    try checks.check("Join: Google's link must be https too",link{$0.meetURL="http://meet.google.com/abc"}==nil)

    // The words of each are read once: the same event with others is another question, also from several threads at once.
    let gone=link{$0.notes="https://zoom.us/j/9"},other=link{$0.notes="https://zoom.us/j/8"},none=link{$0.notes="Sala 3"},back=link{$0.notes="https://zoom.us/j/9"}
    try checks.check("Join: a link changed, taken off or put back is seen",gone=="https://zoom.us/j/9" && other=="https://zoom.us/j/8" && none==nil && back==gone)
    let guarding=NSLock();nonisolated(unsafe) var right=0
    let rooms=(0..<2000).map{index in var value=event("a");value.notes="https://zoom.us/j/\(index + 100)";return value}
    DispatchQueue.concurrentPerform(iterations:8){_ in
        for (index,room) in rooms.enumerated() where CalendarMeeting.link(room)?.absoluteString=="https://zoom.us/j/\(index + 100)"{guarding.withLock{right+=1}}
    }
    try checks.check("Join: asked from several threads at once, each gets its own",right==16000)

    func meet(_ id:String,_ start:Double,_ end:Double,_ change:(inout CalendarEvent)->Void={_ in})->CalendarEvent{
        var value=event(id,start,end);value.meetURL="https://meet.google.com/"+id;change(&value);return value
    }
    func now(_ events:[CalendarEvent],_ hour:Double)->[String]{CalendarMeeting.open(in:events,now:day.addingTimeInterval((hour*3600).rounded())).map(\.event.eventID)}
    let one=[meet("a",16,17)]
    try checks.check("Join: from five minutes before until it ends",now(one,16-5.1/60)==[] && now(one,16-5.0/60)==["a"] && now(one,16.99)==["a"] && now(one,17)==[])
    let row=[meet("a",10,10.5),meet("b",10.5,11)]
    try checks.check("Join: of two in a row both can be joined at 10:25, the one about to begin first",now(row,10.4)==["a"] && now(row,10+25/60.0)==["b","a"] && now(row,10.5)==["b"])
    try checks.check("Join: two that begin together keep their order",now([meet("d",16,17),meet("c",16,16.5)],16)==["c","d"])
    try checks.check("Join: nothing for a declined, cancelled or all-day one, nor without a link",
        now([meet("a",16,17){$0.declined=true},meet("b",16,17){$0.cancelled=true},meet("c",16,17){$0.allDay=true},event("d")],16.5)==[])
    let next={CalendarMeeting.nextChange(in:row,after:day.addingTimeInterval($0*3600))?.timeIntervalSince(day)}
    try checks.check("Join: they are looked at again when each opens and ends",next(9)==10*3600-300 && next(10)==10.5*3600-300 && next(10.45)==10.5*3600 && next(10.5)==11*3600 && next(11)==nil)
}
private let day=ISO8601DateFormatter().date(from:"2026-10-19T00:00:00Z")!
