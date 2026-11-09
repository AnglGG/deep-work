import Foundation
import ActivityAdapter

final class Checks{
    var values:[[String:Any]]=[]
    func check(_ name:String,_ result:@autoclosure()throws->Bool)throws{
        let value=try result();values.append(["name":name,"passed":value]);if !value{throw NSError(domain:name,code:1)}
    }
}

var utc:Calendar={var calendar=Calendar(identifier:.gregorian);calendar.timeZone=TimeZone(identifier:"UTC")!;return calendar}()
/// 2026-11-09 09:00 UTC plus minutes.
func at(_ minutes:Double)->Date{Date(timeIntervalSince1970:1794214800+minutes*60)}
func spans(_ intervals:[UsageInterval])->[String]{intervals.map{"\($0.bundleID):\(Int($0.start.timeIntervalSince(at(0))/60))-\(Int($0.end.timeIntervalSince(at(0))/60))"}}

/// Synthetic App.InFocus event in the measured layout: fields 3 (start/end), 4 (Apple-epoch
/// double) and 6 (bundle ID), surrounded by unrelated fields the reader must skip.
struct Event{var starting:Bool;var minute:Double;var bundle:String;var deleted=false}
func payload(_ event:Event)->[UInt8]{
    var bytes:[UInt8]=[0x0A,4]+Array("ctx1".utf8)+[0x18,event.starting ? 1:0,0x21]
    bytes+=withUnsafeBytes(of:at(event.minute).timeIntervalSinceReferenceDate.bitPattern.littleEndian,Array.init)
    bytes+=[0x28,0x96,0x01,0x32,UInt8(event.bundle.utf8.count)]+Array(event.bundle.utf8)+[0x3D,1,2,3,4]
    return bytes
}
func le32(_ value:Int)->[UInt8]{withUnsafeBytes(of:Int32(value).littleEndian,Array.init)}
func le64(_ value:Double)->[UInt8]{withUnsafeBytes(of:value.bitPattern.littleEndian,Array.init)}

/// SEGB v2: header, 4-aligned records with an 8-byte CRC/unknown prefix, trailer at file end.
/// `size`: a preallocated file, as Biome keeps them (free space before the trailer).
func segb2(_ events:[Event],size:Int?=nil)->Data{
    var body:[UInt8]=[],trailer:[[UInt8]]=[]
    for event in events{
        body+=[0xAA,0xBB,0xCC,0xDD,0,0,0,0]+payload(event)
        trailer.append(le32(body.count)+le32(event.deleted ? 3:1)+le64(at(event.minute).timeIntervalSinceReferenceDate))
        while body.count%4 != 0{body.append(0)}
    }
    let header=Array("SEGB".utf8)+le32(events.count)+le64(at(0).timeIntervalSinceReferenceDate)+[UInt8](repeating:0,count:16)
    let tail=trailer.reversed().flatMap{$0},free=max(0,(size ?? 0)-header.count-body.count-tail.count)
    return Data(header+body+[UInt8](repeating:0,count:free)+tail)
}

/// SEGB v1: 56-byte header with the magic at 52, 32-byte record headers, 8-aligned records.
func segb1(_ events:[Event])->Data{
    var body:[UInt8]=[]
    for event in events{
        let data=payload(event),time=le64(at(event.minute).timeIntervalSinceReferenceDate)
        body+=le32(data.count)+le32(event.deleted ? 3:1)+time+time+[UInt8](repeating:0,count:8)+data
        while body.count%8 != 0{body.append(0)}
    }
    return Data(le32(56+body.count)+[UInt8](repeating:0,count:48)+Array("SEGB".utf8)+body)
}

func stream(_ biome:URL,_ device:String)throws->URL{
    let directory=biome.appendingPathComponent("streams/restricted/App.InFocus/remote/"+device)
    try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true);return directory
}

/// Every path under a tree with its size and modification date.
func snapshot(_ directory:URL)->[String]{
    let manager=FileManager.default
    return (manager.subpaths(atPath:directory.path) ?? []).sorted().map{path in
        let attributes=(try? manager.attributesOfItem(atPath:directory.appendingPathComponent(path).path)) ?? [:]
        return "\(path)|\(attributes[.size] ?? "")|\(attributes[.modificationDate] ?? "")"
    }
}
