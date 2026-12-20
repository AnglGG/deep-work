import Foundation

/// Client half of the lid-closed dead-man lock. Holding the lock is holding one open connection to
/// deepwork-power-watcher's launchd socket: the watcher sets SleepDisabled=1 on "lock" and restores 0
/// as soon as the connection closes or this process exits (EOF or NOTE_EXIT, whichever first).
/// The socket is close-on-exec, so no child of Deep Work can keep the lock alive.
/// Events arrive on a DispatchSource read handler; there is no timer and no heartbeat.
final class LidLockClient:LidLocking{
    /// A hold shorter than this that ends with the watcher gone counts as a quick loss.
    static let stableHold:TimeInterval=5
    /// Quick losses in a row before giving up (a watcher that keeps dying never causes a reconnect loop).
    static let maximumQuickLosses=3

    private let socketPath:String
    private let queue=DispatchQueue(label:"local.angel.deepwork.power.lidlock",qos:.utility)
    private var fd:Int32 = -1
    private var source:DispatchSourceRead?
    private var wanted=false
    private var confirmedAt:TimeInterval?
    private var quickLosses=0
    private var reply=[UInt8]()
    private var onState:((LidLockState)->Void)?

    init(socketPath:String){self.socketPath=socketPath}

    deinit{
        // Never queue.sync here: the last reference may drop on `queue` itself.
        if let source{source.cancel()}else if fd >= 0{Darwin.close(fd)}
    }

    func set(_ held:Bool,_ onState:@escaping (LidLockState)->Void){
        queue.async{[weak self] in
            guard let self else{return}
            self.onState=onState
            guard held != self.wanted else{return}
            self.wanted=held
            self.quickLosses=0
            if held{self.connect()}else{self.close();self.report(.released)}
        }
    }

    private func report(_ state:LidLockState){
        let callback=onState
        DispatchQueue.main.async{callback?(state)}
    }

    private func fail(_ reason:String){close();wanted=false;report(.failed(reason))}

    private func connect(){
        close()
        report(.acquiring)
        guard let next=Self.open(socketPath) else{return fail("sin vigilante instalado")}
        guard Self.send(next,LidLockProtocol.lock) else{Darwin.close(next);return fail("el vigilante no responde")}
        _=fcntl(next,F_SETFL,fcntl(next,F_GETFL)|O_NONBLOCK)
        fd=next;confirmedAt=nil;reply=[]
        let source=DispatchSource.makeReadSource(fileDescriptor:next,queue:queue)
        source.setEventHandler{[weak self] in self?.readable()}
        // The descriptor is closed only once dispatch has let go of it, so a reused number is never confused.
        source.setCancelHandler{Darwin.close(next)}
        self.source=source
        source.resume()
    }

    private func readable(){
        guard fd >= 0 else{return}
        var buffer=[UInt8](repeating:0,count:16)
        let n=read(fd,&buffer,buffer.count)
        if n<0 && (errno == EAGAIN || errno == EINTR){return}
        if n>0{
            reply+=buffer[0..<n]
            guard let end=reply.firstIndex(of:UInt8(ascii:"\n")) else{
                if reply.count>8{fail("respuesta no válida")}
                return
            }
            let line=String(decoding:reply[...end],as:UTF8.self);reply=[]
            if line == LidLockProtocol.ok{confirmedAt=ProcessInfo.processInfo.systemUptime;report(.held)}else{fail("sudo/pmset rechazó el cambio")}
            return
        }
        // The watcher went away while we still want the lock: launchd starts a fresh one on connect,
        // which sets SleepDisabled=1 again. Only after a confirmed hold, and with a cap on quick losses.
        guard wanted,let confirmedAt else{return wanted ? fail("el vigilante se cerró") : close()}
        if ProcessInfo.processInfo.systemUptime-confirmedAt >= Self.stableHold{quickLosses=0}else{quickLosses+=1}
        if quickLosses>Self.maximumQuickLosses{return fail("el vigilante se cierra una y otra vez")}
        connect()
    }

    private func close(){
        if let source{source.cancel();self.source=nil}
        fd = -1;confirmedAt=nil;reply=[]
    }

    private static func send(_ fd:Int32,_ text:String)->Bool{
        let bytes=Array(text.utf8),total=bytes.count;var sent=0
        while sent<total{
            let n=bytes.withUnsafeBytes{write(fd,$0.baseAddress!+sent,total-sent)}
            if n>0{sent+=n}else if n<0 && errno == EINTR{continue}else{return false}
        }
        return true
    }

    static func open(_ path:String)->Int32?{
        let fd=socket(AF_UNIX,SOCK_STREAM,0)
        guard fd >= 0 else{return nil}
        _=fcntl(fd,F_SETFD,FD_CLOEXEC)
        var on:Int32=1
        setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&on,socklen_t(MemoryLayout<Int32>.size))
        var address=sockaddr_un()
        address.sun_family=sa_family_t(AF_UNIX)
        let bytes=Array(path.utf8)
        guard bytes.count<MemoryLayout.size(ofValue:address.sun_path) else{Darwin.close(fd);return nil}
        withUnsafeMutableBytes(of:&address.sun_path){raw in raw.copyBytes(from:bytes)}
        address.sun_len=UInt8(MemoryLayout<sockaddr_un>.size)
        let result=withUnsafePointer(to:&address){$0.withMemoryRebound(to:sockaddr.self,capacity:1){Darwin.connect(fd,$0,socklen_t(MemoryLayout<sockaddr_un>.size))}}
        guard result == 0 else{Darwin.close(fd);return nil}
        return fd
    }

    /// One-shot "recover": force SleepDisabled=0 when nobody holds the lock. Blocking for at most
    /// `timeout` seconds per send/receive (a hung watcher never blocks the caller forever); call off the main thread.
    static func recover(socketPath:String,timeout:Int=5)->Bool{
        guard let fd=open(socketPath) else{return false}
        defer{Darwin.close(fd)}
        var limit=timeval(tv_sec:timeout,tv_usec:0)
        setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&limit,socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd,SOL_SOCKET,SO_SNDTIMEO,&limit,socklen_t(MemoryLayout<timeval>.size))
        guard send(fd,LidLockProtocol.recover) else{return false}
        var line=[UInt8](),buffer=[UInt8](repeating:0,count:8)
        while !line.contains(UInt8(ascii:"\n")) && line.count<8{
            let n=read(fd,&buffer,buffer.count)
            if n>0{line+=buffer[0..<n]}else if n<0 && errno == EINTR{continue}else{return false}
        }
        return String(decoding:line,as:UTF8.self) == LidLockProtocol.ok
    }
}
