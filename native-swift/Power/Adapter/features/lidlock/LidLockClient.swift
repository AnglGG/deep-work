import Foundation

/// Client half of the lid-closed dead-man lock. Holding the lock is holding one open connection to
/// deepwork-power-watcher's launchd socket: the watcher sets SleepDisabled=1 on "lock" and restores 0
/// as soon as the connection closes or this process exits (EOF or NOTE_EXIT, whichever first).
/// The socket is close-on-exec, so no child of Deep Work can keep the lock alive.
/// Events arrive on a DispatchSource read handler; there is no timer and no heartbeat.
final class LidLockClient:LidLocking{
    private let socketPath:String
    private let queue=DispatchQueue(label:"local.angel.deepwork.power.lidlock",qos:.utility)
    private var fd:Int32 = -1
    private var source:DispatchSourceRead?
    private var wanted=false
    private var confirmed=false
    private var onState:((LidLockState)->Void)?

    init(socketPath:String){self.socketPath=socketPath}
    deinit{queue.sync{close()}}

    func set(_ held:Bool,_ onState:@escaping (LidLockState)->Void){
        queue.async{[self] in
            self.onState=onState
            guard held != wanted else{return}
            wanted=held
            if held{connect(retryOnLoss:true)}else{close();report(.released)}
        }
    }

    private func report(_ state:LidLockState){
        let callback=onState
        DispatchQueue.main.async{callback?(state)}
    }

    private func connect(retryOnLoss:Bool){
        close()
        report(.acquiring)
        guard let next=Self.open(socketPath) else{wanted=false;report(.failed("sin vigilante instalado"));return}
        fd=next;confirmed=false
        var line=Array(LidLockProtocol.lock.utf8)
        guard write(fd,&line,line.count) == line.count else{close();wanted=false;report(.failed("el vigilante no responde"));return}
        let source=DispatchSource.makeReadSource(fileDescriptor:fd,queue:queue)
        source.setEventHandler{[weak self] in self?.readable(retryOnLoss:retryOnLoss)}
        self.source=source
        source.resume()
    }

    private func readable(retryOnLoss:Bool){
        var buffer=[UInt8](repeating:0,count:16)
        let n=read(fd,&buffer,buffer.count)
        if n>0{
            let reply=String(decoding:buffer[0..<n],as:UTF8.self)
            if reply == LidLockProtocol.ok{confirmed=true;report(.held)}
            else{close();wanted=false;report(.failed("sudo/pmset rechazó el cambio"))}
            return
        }
        if n<0 && (errno == EAGAIN || errno == EINTR){return}
        // The watcher went away while we still want the lock: launchd starts a fresh one on connect,
        // which sets SleepDisabled=1 again. Only once per confirmed hold, so a failing watcher never loops.
        let reconnect=wanted && confirmed && retryOnLoss
        close()
        if reconnect{connect(retryOnLoss:false)}else if wanted{wanted=false;report(.failed("el vigilante se cerró"))}
    }

    private func close(){
        if let source{source.cancel();self.source=nil}
        if fd >= 0{Darwin.close(fd);fd = -1}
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

    /// One-shot "recover": force SleepDisabled=0 when nobody holds the lock. Blocking; call off the main thread.
    static func recover(socketPath:String)->Bool{
        guard let fd=open(socketPath) else{return false}
        defer{Darwin.close(fd)}
        var line=Array(LidLockProtocol.recover.utf8)
        guard write(fd,&line,line.count) == line.count else{return false}
        var buffer=[UInt8](repeating:0,count:8)
        let n=read(fd,&buffer,buffer.count)
        return n>0 && String(decoding:buffer[0..<n],as:UTF8.self) == LidLockProtocol.ok
    }
}
