import Foundation
import AppKit
import PowerAdapter

// Controller rules with fakes, plus the real C watcher end to end on a private socket with a stub pmset
// (no sudo, no launchd, no system setting touched).
let app=NSApplication.shared;app.setActivationPolicy(.prohibited)
let root=URL(fileURLWithPath:CommandLine.arguments[1]);try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
var values:[[String:Any]]=[],errorText=""
func check(_ name:String,_ ok:Bool){advanced();values.append(["name":name,"passed":ok]);if !ok && errorText.isEmpty{errorText="failed: "+name}}

final class FakeAssertion:PowerAssertionHolding{var held:KeepAwakeAssertion?;var log:[String]=[]
    func hold(_ kind:KeepAwakeAssertion?)->Bool{if kind != held{log.append(kind?.rawValue ?? "none")};held=kind;return true}}
final class FakeConditions:PowerConditionsSource{var now=PowerConditions(onCharger:true,batteryPercent:80,thermal:.nominal);var callback:((PowerConditions)->Void)?;var starts=0
    func start(_ c:@escaping (PowerConditions)->Void)->PowerConditions{starts+=1;callback=c;return now}
    func stop(){callback=nil}
    func send(_ c:PowerConditions){now=c;callback?(c)}}
final class FakeLock:LidLocking{var held=false;var log:[Bool]=[];var state:((LidLockState)->Void)?
    func set(_ h:Bool,_ s:@escaping (LidLockState)->Void){log.append(h);held=h;state=s;s(h ? .held : .released)}}

let a=FakeAssertion(),c=FakeConditions(),l=FakeLock()
let k=KeepAwakeController(assertion:a,conditions:c,lidLock:l)
check("starts off without observing",c.starts == 0 && c.callback == nil && a.held == nil)
k.request(.awake)
check("awake holds the display assertion, the lid lock and observes",a.held == .preventDisplaySleep && c.callback != nil && l.held && k.status.lidLock == .held)
k.request(.displayOff)
check("display off switches to the system assertion and keeps the lock",a.held == .preventSystemSleep && l.held && l.log == [true])
c.send(PowerConditions(onCharger:false,batteryPercent:80,thermal:.nominal))
check("unplugging releases the lock but keeps the system awake",!l.held && a.held == .preventSystemSleep && k.status.decision.limit == .lidNeedsCharger)
c.send(PowerConditions(onCharger:false,batteryPercent:10,thermal:.nominal))
check("low battery releases everything",a.held == nil && !l.held && k.status.decision.limit == .lowBattery)
c.send(PowerConditions(onCharger:true,batteryPercent:11,thermal:.nominal))
check("charger restores the requested mode",l.held && a.held == .preventSystemSleep)
c.send(PowerConditions(onCharger:true,batteryPercent:11,thermal:.serious))
check("heat drops the lock",!l.held && a.held == .preventSystemSleep && k.status.decision.limit == .hot)
c.send(PowerConditions(onCharger:true,batteryPercent:11,thermal:.critical))
check("critical heat releases everything",a.held == nil && !l.held)
c.send(PowerConditions(onCharger:true,batteryPercent:11,thermal:.nominal))
k.request(.off)
check("off releases and stops observing",a.held == nil && !l.held && c.callback == nil && k.status.conditions == nil)
let a2=FakeAssertion(),l2=FakeLock(),k2=KeepAwakeController(assertion:a2,conditions:FakeConditions(),lidLock:l2)
k2.request(.displayOff);k2.request(.awake)
check("switching modes keeps the lock and swaps the assertion",a2.log == ["preventSystemSleep","preventDisplaySleep"] && l2.log == [true])
k2.request(.off)
check("off releases the lock after the assertion",a2.log.suffix(1) == ["none"] && !l2.held)
let k3=KeepAwakeController(assertion:FakeAssertion(),conditions:FakeConditions(),lidLock:l2)
k3.request(.awake);l2.state?(.failed("x"))
check("lock failure is reported",k3.status.lidLock == .failed("x"))
let c3=FakeConditions(),l3=FakeLock(),k4=KeepAwakeController(assertion:FakeAssertion(),conditions:c3,lidLock:l3)
k4.request(.awake);l3.state?(.failed("x"));let asks=l3.log.count
c3.send(PowerConditions(onCharger:true,batteryPercent:70,thermal:.fair))
check("a failed lock is not retried on battery or thermal notices",l3.log.count == asks)
c3.send(PowerConditions(onCharger:false,batteryPercent:70,thermal:.fair));c3.send(PowerConditions(onCharger:true,batteryPercent:70,thermal:.fair))
check("a failed lock is retried when the charger comes back",l3.log.last == true && l3.log.count > asks && k4.status.lidLock == .held)
k3.request(.off);l2.state?(.held)
check("a late lock callback never resurrects it",k3.status.lidLock == .released || k3.status.lidLock == .failed("x"))

// Real watcher, private socket, stub pmset.
func run(_ args:[String],env:[String:String]=[:])->Process{let p=Process();p.executableURL=URL(fileURLWithPath:args[0]);p.arguments=Array(args.dropFirst())
    p.environment=ProcessInfo.processInfo.environment.merging(env){$1};try! p.run();return p}
let here=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
let work=URL(fileURLWithPath:"/private/tmp").appendingPathComponent("dwpt-\(getpid())")
try? FileManager.default.removeItem(at:work);try FileManager.default.createDirectory(at:work,withIntermediateDirectories:true)
let watcher=work.appendingPathComponent("w").path,stub=work.appendingPathComponent("pmset").path,stubLog=work.appendingPathComponent("log").path
let cc=run(["/usr/bin/xcrun","clang","-O2","-DDEEPWORK_POWER_TEST","-mmacosx-version-min=27.0",here.appendingPathComponent("watcher/power-watcher.c").path,"-o",watcher]);cc.waitUntilExit()
try "#!/bin/sh\necho \"$3\" >> \(stubLog)\n".write(toFile:stub,atomically:true,encoding:.utf8)
chmod(stub,0o755)
check("watcher compiles",cc.terminationStatus == 0)
let sock=work.appendingPathComponent("s").path
func listener()->Int32{let fd=socket(AF_UNIX,SOCK_STREAM,0);var addr=sockaddr_un();addr.sun_family=sa_family_t(AF_UNIX)
    withUnsafeMutableBytes(of:&addr.sun_path){$0.copyBytes(from:Array(sock.utf8))};addr.sun_len=UInt8(MemoryLayout<sockaddr_un>.size)
    unlink(sock);_=withUnsafePointer(to:&addr){$0.withMemoryRebound(to:sockaddr.self,capacity:1){bind(fd,$0,socklen_t(MemoryLayout<sockaddr_un>.size))}};listen(fd,8);return fd}
func stubLines()->[String]{((try? String(contentsOfFile:stubLog,encoding:.utf8)) ?? "").split(separator:"\n").map(String.init)}
func pending(_ fd:Int32)->Bool{var p=pollfd(fd:fd,events:Int16(POLLIN),revents:0);return poll(&p,1,3000) == 1}
func waitFor(_ cond:()->Bool)->Bool{for _ in 0..<300{if cond(){return true};RunLoop.current.run(until:Date().addingTimeInterval(0.01))};return cond()}
if cc.terminationStatus == 0{
    let lfd=listener()
    let w=Process();w.executableURL=URL(fileURLWithPath:watcher);w.arguments=["--listen-fd","\(lfd)"]
    w.environment=["DEEPWORK_POWER_PMSET":stub]
    // Foundation's Process closes inherited fds except 0-2; hand the listener over as stdin and pass --listen-fd 0.
    w.standardInput=FileHandle(fileDescriptor:lfd);w.arguments=["--listen-fd","0"]
    let real=KeepAwakeController(assertion:FakeAssertion(),conditions:FakeConditions(),lidLock:LidLockClientForTests.make(sock))
    real.request(.displayOff);_=pending(lfd);try w.run()
    check("watcher sets SleepDisabled=1 on lock",waitFor{stubLines() == ["1"]} && waitFor{real.status.lidLock == .held})
    real.request(.off)
    check("closing the connection restores 0 and the watcher exits",waitFor{stubLines() == ["1","0"]} && waitFor{!w.isRunning})
    // A client process killed with SIGKILL: the watcher restores 0.
    let w2=Process();w2.executableURL=URL(fileURLWithPath:watcher);w2.arguments=["--listen-fd","0"];w2.environment=["DEEPWORK_POWER_PMSET":stub]
    w2.standardInput=FileHandle(fileDescriptor:lfd)
    let victim=run(["/usr/bin/python3","-c","import socket,signal;s=socket.socket(socket.AF_UNIX);s.connect('\(sock)');s.sendall(b'lock\\n');s.recv(4);print('held',flush=True);signal.pause()"])
    _=pending(lfd);try w2.run()
    check("second lock",waitFor{stubLines().count == 3})
    kill(victim.processIdentifier,SIGKILL)
    check("kill -9 of the holder restores 0",waitFor{stubLines() == ["1","0","1","0"]} && waitFor{!w2.isRunning})
    // recover with nobody holding: forces 0 and exits.
    let w3=Process();w3.executableURL=URL(fileURLWithPath:watcher);w3.arguments=["--listen-fd","0"];w3.environment=["DEEPWORK_POWER_PMSET":stub]
    w3.standardInput=FileHandle(fileDescriptor:lfd)
    var recovered=false,recoverDone=false
    DispatchQueue.global().async{let ok=KeepAwakeController.recoverForTests(sock);DispatchQueue.main.async{recovered=ok;recoverDone=true}}
    _=pending(lfd);try w3.run()
    check("recover forces 0 without holders",waitFor{recoverDone} && recovered && stubLines().last == "0" && waitFor{!w3.isRunning})
    // Started by launchd at login with nobody connected (RunAtLoad): exits at once without touching anything here
    // (the stub is only reached if SleepDisabled reads 1 on this Mac).
    let before=stubLines().count,w4=Process();w4.executableURL=URL(fileURLWithPath:watcher);w4.arguments=["--listen-fd","0"];w4.environment=["DEEPWORK_POWER_PMSET":stub]
    w4.standardInput=FileHandle(fileDescriptor:lfd);try w4.run()
    check("login start without a client exits",waitFor{!w4.isRunning} && w4.terminationStatus == 0 && stubLines().count == before + (KeepAwakeController.sleepDisabled() == true ? 1 : 0))
    // Logout / bootout: SIGTERM with a holder still connected restores 0 (nobody else would).
    let w5=Process();w5.executableURL=URL(fileURLWithPath:watcher);w5.arguments=["--listen-fd","0"];w5.environment=["DEEPWORK_POWER_PMSET":stub]
    w5.standardInput=FileHandle(fileDescriptor:lfd)
    let holder=run(["/usr/bin/python3","-c","import socket,signal;s=socket.socket(socket.AF_UNIX);s.connect('\(sock)');s.sendall(b'lock\\n');s.recv(4);signal.pause()"])
    let held=stubLines().count
    _=pending(lfd);try w5.run()
    check("lock before SIGTERM",waitFor{stubLines().count == held + 1 && stubLines().last == "1"})
    w5.terminate()
    check("SIGTERM with a holder restores 0",waitFor{stubLines().last == "0"} && waitFor{!w5.isRunning})
    kill(holder.processIdentifier,SIGKILL)

    // Review H2: two connections of one process (lock + recover); closing the recover one must not
    // remove NOTE_EXIT for the holder. A child keeps the lock socket open, so only NOTE_EXIT can release.
    func watcherRun()->Process{let w=Process();w.executableURL=URL(fileURLWithPath:watcher);w.arguments=["--listen-fd","0"]
        w.environment=["DEEPWORK_POWER_PMSET":stub];w.standardInput=FileHandle(fileDescriptor:lfd);return w}
    let script=work.appendingPathComponent("two.py").path
    try """
    import socket,os,signal,sys
    a=socket.socket(socket.AF_UNIX);a.connect(sys.argv[1]);a.sendall(b'lock\\n');a.recv(4)
    b=socket.socket(socket.AF_UNIX);b.connect(sys.argv[1]);b.sendall(b'recover\\n');b.recv(4);b.close()
    os.set_inheritable(a.fileno(),True)
    if os.fork()==0:
        signal.pause()
    print('ready',flush=True);signal.pause()
    """.write(toFile:script,atomically:true,encoding:.utf8)
    let w6=watcherRun()
    let two=Process();two.executableURL=URL(fileURLWithPath:"/usr/bin/python3");two.arguments=[script,sock]
    let twoOut=Pipe();two.standardOutput=twoOut;try two.run()
    let mark6=stubLines().count
    _=pending(lfd);try w6.run()
    _=twoOut.fileHandleForReading.availableData
    check("same-process second connection keeps the lock",waitFor{stubLines().count == mark6 + 1 && stubLines().last == "1"})
    kill(two.processIdentifier,SIGKILL)
    check("NOTE_EXIT still releases after the other connection closed",waitFor{stubLines().last == "0"})
    _=run(["/usr/bin/pkill","-9","-f",script]).waitUntilExit()
    check("watcher exits once the inherited socket closes",waitFor{!w6.isRunning})

    // Review H4/H7: an idle connection is dropped after the handshake timeout and never blocks a release;
    // a flood of "lock" lines on one connection is cut at the second one.
    let w7=watcherRun()
    let idle=run(["/usr/bin/python3","-c","import socket,signal;s=socket.socket(socket.AF_UNIX);s.connect('\(sock)');signal.pause()"])
    _=pending(lfd);try w7.run()
    let flood=run(["/usr/bin/python3","-c","import socket,signal;s=socket.socket(socket.AF_UNIX);s.connect('\(sock)');s.sendall(b'lock\\n'*5000);signal.pause()"])
    check("flooding connection is dropped and its lock released",waitFor{stubLines().last == "0"})
    let mark7=stubLines().count
    let holder7=run(["/usr/bin/python3","-c","import socket,signal;s=socket.socket(socket.AF_UNIX);s.connect('\(sock)');s.sendall(b'lock\\n');s.recv(4);signal.pause()"])
    check("lock with an idle client around",waitFor{stubLines().count > mark7 && stubLines().last == "1"})
    kill(holder7.processIdentifier,SIGKILL)
    check("release with an idle client around",waitFor{stubLines().last == "0"})
    for _ in 0..<500 where w7.isRunning{RunLoop.current.run(until:Date().addingTimeInterval(0.01))}
    check("idle client dropped after the handshake timeout, watcher gone",!w7.isRunning)
    kill(idle.processIdentifier,SIGKILL);kill(flood.processIdentifier,SIGKILL)

    // Second review, item 1: pmset/sudo refusing (no sudoers rule) answers "err" and exits 0 when the
    // flag reads clear, so launchd never restarts it in a loop.
    let failing=work.appendingPathComponent("failing").path
    try "#!/bin/sh\nexit 1\n".write(toFile:failing,atomically:true,encoding:.utf8);chmod(failing,0o755)
    let w8=Process();w8.executableURL=URL(fileURLWithPath:watcher);w8.arguments=["--listen-fd","0"];w8.environment=["DEEPWORK_POWER_PMSET":failing]
    w8.standardInput=FileHandle(fileDescriptor:lfd)
    var refused=false,refusedDone=false
    DispatchQueue.global().async{
        let fd=socket(AF_UNIX,SOCK_STREAM,0);var addr=sockaddr_un();addr.sun_family=sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of:&addr.sun_path){$0.copyBytes(from:Array(sock.utf8))};addr.sun_len=UInt8(MemoryLayout<sockaddr_un>.size)
        _=withUnsafePointer(to:&addr){$0.withMemoryRebound(to:sockaddr.self,capacity:1){connect(fd,$0,socklen_t(MemoryLayout<sockaddr_un>.size))}}
        _=write(fd,"lock\n",5);var b=[UInt8](repeating:0,count:8);let n=read(fd,&b,8);close(fd)
        DispatchQueue.main.async{refused=n>0 && String(decoding:b[0..<n],as:UTF8.self) == "err\n";refusedDone=true}
    }
    _=pending(lfd);try w8.run()
    check("refused pmset answers err",waitFor{refusedDone} && refused)
    check("refused pmset exits 0 (no launchd restart loop)",waitFor{!w8.isRunning} && w8.terminationStatus == (KeepAwakeController.sleepDisabled() == true ? 1 : 0))
    // Guard (Amphetamine-Enhancer #42/#46): something else writes SleepDisabled=0 while the lock is held; the watcher
    // reads the flag on its background timer and writes 1 again. The stub also keeps a flag file the watcher reads.
    let flag=work.appendingPathComponent("flag").path,flagStub=work.appendingPathComponent("pmsetflag").path
    try "#!/bin/sh\necho \"$3\" >> \(stubLog)\nprintf %s \"$3\" > \(flag)\n".write(toFile:flagStub,atomically:true,encoding:.utf8);chmod(flagStub,0o755)
    let w9=Process();w9.executableURL=URL(fileURLWithPath:watcher);w9.arguments=["--listen-fd","0"]
    w9.environment=["DEEPWORK_POWER_PMSET":flagStub,"DEEPWORK_POWER_FLAG":flag,"DEEPWORK_POWER_GUARD":"1"];w9.standardInput=FileHandle(fileDescriptor:lfd)
    let holder9=run(["/usr/bin/python3","-c","import socket,signal;s=socket.socket(socket.AF_UNIX);s.connect('\(sock)');s.sendall(b'lock\\n');s.recv(4);signal.pause()"])
    let mark9=stubLines().count
    _=pending(lfd);try w9.run()
    check("guard: lock sets the flag",waitFor{stubLines().count == mark9 + 1 && (try? String(contentsOfFile:flag,encoding:.utf8)) == "1"})
    try "0".write(toFile:flag,atomically:true,encoding:.utf8)
    let cleared=Date()
    var restored=false
    for _ in 0..<1500 where !restored{RunLoop.current.run(until:Date().addingTimeInterval(0.01));restored=(try? String(contentsOfFile:flag,encoding:.utf8)) == "1"}
    let guardLatency=Date().timeIntervalSince(cleared)
    values.append(["name":"guard latency with a 1 s period (s)","passed":true,"value":guardLatency])
    check("guard: a flag cleared behind its back is written again while the lock is held",restored && stubLines().suffix(2) == ["1","1"])
    kill(holder9.processIdentifier,SIGKILL)
    check("guard: the holder's death still restores 0 and the watcher exits",waitFor{stubLines().last == "0"} && waitFor{!w9.isRunning})
    let mark9b=stubLines().count
    for _ in 0..<3{RunLoop.current.run(until:Date().addingTimeInterval(1))}
    check("guard: nothing runs once the lock is gone",stubLines().count == mark9b)
    close(lfd)
}
try? FileManager.default.removeItem(at:work)

let report:[String:Any]=["passed":errorText.isEmpty,"checks":values,"error":errorText,
    "verification":["becameActive":app.isActive],"windowCountVisible":app.windows.filter(\.isVisible).count,
    "nativeAudio":["outputMuted":true],"services":"fake assertion/conditions/lock; real C watcher on a private socket with a stub pmset; no IOKit assertion, sudo or launchd"]
try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:root.appendingPathComponent("native-module.json"))
if !errorText.isEmpty{fputs(errorText+"\n",stderr);exit(1)}
