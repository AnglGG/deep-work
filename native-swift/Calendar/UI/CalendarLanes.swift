import Foundation

struct CalendarLane {
    let event: CalendarEvent, lane: Int, count: Int
}
enum CalendarLanes {
    static func layout(_ events:[CalendarEvent])->[CalendarLane] {
        var output:[CalendarLane]=[], cluster:[CalendarEvent]=[], clusterEnd=Date.distantPast
        func finish() {
            var ends:[Date]=[], placed:[(CalendarEvent,Int)]=[]
            for event in cluster {
                let start=CalendarDates.parse(event.start) ?? .distantPast, end=CalendarDates.parse(event.end) ?? start
                let lane=ends.firstIndex{$0<=start} ?? ends.count
                if lane==ends.count{ends.append(end)}else{ends[lane]=end}
                placed.append((event,lane))
            }
            output += placed.map{CalendarLane(event:$0.0,lane:$0.1,count:ends.count)};cluster=[]
        }
        for event in events.sorted(by:{$0.start<$1.start}) {
            let start=CalendarDates.parse(event.start) ?? .distantPast
            if start>=clusterEnd{finish()}
            cluster.append(event);clusterEnd=max(clusterEnd,CalendarDates.parse(event.end) ?? start)
        }
        finish();return output
    }
}
