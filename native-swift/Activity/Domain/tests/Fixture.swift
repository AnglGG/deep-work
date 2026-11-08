import Foundation
import ActivityDomain

final class Checks{
    var values:[[String:Any]]=[]
    func check(_ name:String,_ result:@autoclosure()throws->Bool)throws{
        let value=try result();values.append(["name":name,"passed":value]);if !value{throw NSError(domain:name,code:1)}
    }
}

var utc:Calendar={var calendar=Calendar(identifier:.gregorian);calendar.timeZone=TimeZone(identifier:"UTC")!;calendar.firstWeekday=2;return calendar}()
/// 2026-11-09 (Monday) 09:00 UTC plus minutes.
func at(_ minutes:Double,day:Int=0)->Date{Date(timeIntervalSince1970:1794214800+Double(day)*86400+minutes*60)}
let editor=UsageApp(bundleID:"com.example.editor",name:"Editor"),browser=UsageApp(bundleID:"com.example.browser",name:"Browser")
func mac(_ bundle:String,_ start:Double,_ end:Double)->UsageInterval{UsageInterval(device:.mac,bundleID:bundle,start:at(start),end:at(end))}
func phone(_ bundle:String,_ start:Double,_ end:Double)->UsageInterval{UsageInterval(device:.iphone,bundleID:bundle,start:at(start),end:at(end))}
func minutes(_ value:TimeInterval)->Double{(value/60*1000).rounded()/1000}
