import Foundation
import ActivityAdapter

func sqlite(_ database:URL,_ sql:String)throws{
    let process=Process();process.executableURL=URL(fileURLWithPath:"/usr/bin/sqlite3");process.arguments=[database.path,sql]
    try process.run();process.waitUntilExit()
    if process.terminationStatus != 0{throw NSError(domain:"sqlite fixture",code:Int(process.terminationStatus))}
}

func readerChecks(_ root:URL,_ checks:Checks)throws{
    let biome=root.appendingPathComponent("biome");try? FileManager.default.removeItem(at:biome)
    let phone=try stream(biome,"PHONE-2"),mac=try stream(biome,"MAC-1")
    try segb2([Event(starting:true,minute:0,bundle:"com.example.phone.a"),Event(starting:false,minute:10,bundle:"com.example.phone.a"),
               Event(starting:true,minute:10,bundle:"com.example.phone.b"),Event(starting:true,minute:11,bundle:"com.example.phone.c",deleted:true),Event(starting:false,minute:12,bundle:"com.example.phone.c",deleted:true),
               Event(starting:false,minute:15,bundle:"com.example.phone.b"),Event(starting:false,minute:16,bundle:"com.example.phone.d"),
               Event(starting:true,minute:17,bundle:"com.example.phone.e")]).write(to:phone.appendingPathComponent("100"))
    let second=[Event(starting:false,minute:20,bundle:"com.example.phone.e"),Event(starting:true,minute:22,bundle:"com.example.phone.a"),
                Event(starting:false,minute:23,bundle:"com.example.phone.a")]
    try segb1(second).write(to:phone.appendingPathComponent("200"))
    try segb2([Event(starting:true,minute:0,bundle:"com.example.mac.only"),Event(starting:false,minute:30,bundle:"com.example.mac.only")]).write(to:mac.appendingPathComponent("1"))
    try FileManager.default.setAttributes([.modificationDate:Date()],ofItemAtPath:mac.path)
    try FileManager.default.setAttributes([.modificationDate:Date(timeIntervalSinceNow:-3600)],ofItemAtPath:phone.path)
    try FileManager.default.createDirectory(at:biome.appendingPathComponent("sync"),withIntermediateDirectories:true)
    try sqlite(biome.appendingPathComponent("sync/sync.db"),"CREATE TABLE DevicePeer(device_identifier TEXT, platform INTEGER, name TEXT); INSERT INTO DevicePeer VALUES ('MAC-1',1,'Mac'),('phone-2',2,'iPhone');")

    let before=snapshot(biome)
    let reader=IPhoneUsageReader(biomeDirectory:biome)
    guard case .success(let all)=reader.read(since:.distantPast) else{throw NSError(domain:"reader failed",code:1)}
    try checks.check("Reads the iOS device chosen by sync.db DevicePeer, not the newest remote dir",!all.contains{$0.bundleID=="com.example.mac.only"})
    try checks.check("Pairs start and end per bundle across v2 and v1 segment files",spans(all)==["com.example.phone.a:0-10","com.example.phone.b:10-15","com.example.phone.e:17-20","com.example.phone.a:22-23"])
    try checks.check("Skips deleted records and ends without a start",!all.contains{$0.bundleID.hasSuffix(".c") || $0.bundleID.hasSuffix(".d")})
    try checks.check("iPhone intervals carry only device, bundle and times",all.allSatisfy{$0.device == .iphone && $0.appName==nil})
    try checks.check("Never writes inside Biome (sizes and dates unchanged)",snapshot(biome)==before)
    guard case .success(let recent)=reader.read(since:at(18)) else{throw NSError(domain:"reader failed",code:2)}
    try checks.check("since keeps intervals that end after it",spans(recent)==["com.example.phone.e:17-20","com.example.phone.a:22-23"])

    try segb1(second+[Event(starting:true,minute:30,bundle:"com.example.phone.f"),Event(starting:false,minute:35,bundle:"com.example.phone.f"),
                      Event(starting:true,minute:40,bundle:"com.example.phone.g")]).write(to:phone.appendingPathComponent("200"))
    guard case .success(let grown)=reader.read(since:.distantPast) else{throw NSError(domain:"reader failed",code:3)}
    try checks.check("Incremental read adds new records without duplicates",spans(grown)==spans(all)+["com.example.phone.f:30-35"])
    try segb2([Event(starting:false,minute:45,bundle:"com.example.phone.g")]).write(to:phone.appendingPathComponent("300"))
    guard case .success(let paired)=reader.read(since:at(36)) else{throw NSError(domain:"reader failed",code:4)}
    try checks.check("An open start pairs with its end in a later read",spans(paired)==["com.example.phone.g:40-45"])

    try FileManager.default.removeItem(at:biome.appendingPathComponent("sync"))
    try FileManager.default.removeItem(at:mac)
    try checks.check("Without a confirmed iOS peer nothing is read as iPhone",IPhoneUsageReader(biomeDirectory:biome).read(since:.distantPast) == .failure(.noDevice))

    let revised=root.appendingPathComponent("revised");try? FileManager.default.removeItem(at:revised)
    let directory=try stream(revised,"PHONE-3")
    try FileManager.default.createDirectory(at:revised.appendingPathComponent("sync"),withIntermediateDirectories:true)
    try sqlite(revised.appendingPathComponent("sync/sync.db"),"CREATE TABLE DevicePeer(device_identifier TEXT, platform INTEGER); INSERT INTO DevicePeer VALUES ('PHONE-3',2);")
    let pairA=[Event(starting:true,minute:0,bundle:"com.example.phone.a"),Event(starting:false,minute:5,bundle:"com.example.phone.a")]
    try segb2(pairA).write(to:directory.appendingPathComponent("1"))
    let revisions=IPhoneUsageReader(biomeDirectory:revised)
    _ = revisions.read(since:.distantPast)
    try segb2([Event(starting:true,minute:0,bundle:"com.example.phone.a",deleted:true),Event(starting:false,minute:5,bundle:"com.example.phone.a",deleted:true),
               Event(starting:true,minute:6,bundle:"com.example.phone.b"),Event(starting:false,minute:9,bundle:"com.example.phone.b")]).write(to:directory.appendingPathComponent("1"))
    try FileManager.default.setAttributes([.modificationDate:Date(timeIntervalSinceNow:60)],ofItemAtPath:directory.appendingPathComponent("1").path)
    guard case .success(let after)=revisions.read(since:.distantPast) else{throw NSError(domain:"reader failed",code:6)}
    try checks.check("Records deleted after a read disappear and later records are kept",spans(after)==["com.example.phone.b:6-9"])

    // Biome writes in place: same size, same modification date, new records.
    let fixed=Date(timeIntervalSinceNow:-7200),file=directory.appendingPathComponent("1")
    try segb2(pairA,size:4096).write(to:file);try FileManager.default.setAttributes([.modificationDate:fixed],ofItemAtPath:file.path)
    let inPlace=IPhoneUsageReader(biomeDirectory:revised)
    _ = inPlace.read(since:.distantPast)
    try segb2(pairA+[Event(starting:true,minute:10,bundle:"com.example.phone.c"),Event(starting:false,minute:12,bundle:"com.example.phone.c")],size:4096).write(to:file)
    try FileManager.default.setAttributes([.modificationDate:fixed],ofItemAtPath:file.path)
    guard case .success(let grownInPlace)=inPlace.read(since:.distantPast) else{throw NSError(domain:"reader failed",code:7)}
    try checks.check("Records written in place (same size and date) are read",spans(grownInPlace)==["com.example.phone.a:0-5","com.example.phone.c:10-12"])
    // Budget: like Biome on Ángel's Mac, three preallocated 512 KB segments; an unchanged read only hashes them.
    for name in ["2","3"]{try segb2(pairA,size:524_288).write(to:directory.appendingPathComponent(name))}
    try segb2(pairA,size:524_288).write(to:file)
    _ = inPlace.read(since:.distantPast)
    let clock=ContinuousClock(),timed=clock.measure{for _ in 0..<5{_ = inPlace.read(since:.distantPast)}}
    let perRead=Double(timed.components.seconds)*1000+Double(timed.components.attoseconds)/1e15/5
    try checks.check("An unchanged read of three 512 KB segments stays under 20 ms (\(Int(perRead.rounded())) ms)",perRead<20)
}

func peer(_ biome:URL)throws{
    try FileManager.default.createDirectory(at:biome.appendingPathComponent("sync"),withIntermediateDirectories:true)
    try sqlite(biome.appendingPathComponent("sync/sync.db"),"CREATE TABLE DevicePeer(device_identifier TEXT, platform INTEGER); INSERT INTO DevicePeer VALUES ('PHONE',2);")
}

func unavailableChecks(_ root:URL,_ checks:Checks)throws{
    func result(_ name:String,_ prepare:(URL)throws->Void)throws->Result<[UsageInterval],ActivityUnavailable>{
        let biome=root.appendingPathComponent(name);try? FileManager.default.removeItem(at:biome)
        try FileManager.default.createDirectory(at:biome,withIntermediateDirectories:true);try prepare(biome)
        return IPhoneUsageReader(biomeDirectory:biome).read(since:.distantPast)
    }
    try checks.check("No Biome stream is «no device»",try result("missing"){_ in} == .failure(.noDevice))
    try checks.check("An empty remote directory is «no device»",try result("empty"){try FileManager.default.createDirectory(at:$0.appendingPathComponent("streams/restricted/App.InFocus/remote"),withIntermediateDirectories:true)} == .failure(.noDevice))
    var locked:URL?
    let denied=try result("denied"){biome in
        let remote=biome.appendingPathComponent("streams/restricted/App.InFocus/remote")
        try FileManager.default.createDirectory(at:remote.appendingPathComponent("PHONE"),withIntermediateDirectories:true)
        try FileManager.default.setAttributes([.posixPermissions:0],ofItemAtPath:remote.path);locked=remote
    }
    if let locked{try FileManager.default.setAttributes([.posixPermissions:0o755],ofItemAtPath:locked.path)}
    try checks.check("A permission error (no Full Disk Access) is typed, not a crash",denied == .failure(.noPermission))
    let garbage=try result("garbage"){biome in
        let directory=try stream(biome,"PHONE");try peer(biome)
        try Data("not a segment".utf8).write(to:directory.appendingPathComponent("1"))
        try Data(Array("SEGB".utf8)+le32(0x7fffffff)+[UInt8](repeating:0xFF,count:40)).write(to:directory.appendingPathComponent("2"))
        try Data(segb2([Event(starting:true,minute:0,bundle:"com.example.x")]).prefix(50)).write(to:directory.appendingPathComponent("3"))
    }
    try checks.check("Garbage, truncated or oversized segments are «unrecognized format»",garbage == .failure(.unrecognizedFormat))
    let foreign=try result("foreign"){biome in
        let header:[UInt8]=Array("SEGB".utf8)+le32(1)+[UInt8](repeating:0,count:24)
        let record:[UInt8]=[0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF],trailer:[UInt8]=le32(8)+le32(1)+le64(0)
        try Data(header+record+trailer).write(to:try stream(biome,"PHONE").appendingPathComponent("1"));try peer(biome)
    }
    try checks.check("Valid SEGB without App.InFocus fields is «unrecognized format»",foreign == .failure(.unrecognizedFormat))
}
