import Foundation

public enum LidLockState:Equatable,Sendable{
    case released,acquiring,held
    case failed(String)
}

public struct KeepAwakeStatus:Equatable,Sendable{
    public var requested:KeepAwakeMode
    public var decision:KeepAwakeDecision
    public var conditions:PowerConditions?
    public var lidLock:LidLockState
}

/// Seams for tests; production uses the IOKit assertion, IOPS/thermal notifications and the watcher socket.
public protocol PowerAssertionHolding:AnyObject{@discardableResult func hold(_ kind:KeepAwakeAssertion?)->Bool}
public protocol PowerConditionsSource:AnyObject{
    func start(_ onChange:@escaping (PowerConditions)->Void)->PowerConditions
    func stop()
}
public protocol LidLocking:AnyObject{func set(_ held:Bool,_ onState:@escaping (LidLockState)->Void)}

/// Keeps the Mac awake on request. Main-thread only. Resource rule: with `.off` it holds nothing,
/// observes nothing and owns no timer; with a mode on it only waits for system notifications.
public final class KeepAwakeController{
    public private(set) var status:KeepAwakeStatus
    public var onChange:((KeepAwakeStatus)->Void)?
    public private(set) var policy:KeepAwakePolicy
    private let assertion:PowerAssertionHolding
    private let conditions:PowerConditionsSource
    private let lidLock:LidLocking
    private var observing=false
    /// Each lid-lock request gets a number; callbacks from an older request are ignored.
    private var lidGeneration=0

    public init(policy:KeepAwakePolicy?=nil,assertion:PowerAssertionHolding,conditions:PowerConditionsSource,lidLock:LidLocking){
        self.policy=policy ?? KeepAwakePolicy();self.assertion=assertion;self.conditions=conditions;self.lidLock=lidLock
        status=KeepAwakeStatus(requested:.off,decision:KeepAwakeDecision(effective:.off),conditions:nil,lidLock:.released)
    }

    /// Production wiring. `socketPath` is the watcher's launchd socket (see `KeepAwakeController.socketPath`).
    public convenience init(policy:KeepAwakePolicy?=nil,socketPath:String=KeepAwakeController.socketPath){
        self.init(policy:policy,assertion:SystemPowerAssertion(),conditions:SystemPowerConditions(),lidLock:LidLockClient(socketPath:socketPath))
    }

    public func request(_ mode:KeepAwakeMode){
        status.requested=mode
        if mode == .off{
            if observing{conditions.stop();observing=false}
            status.conditions=nil
        }else if !observing{
            observing=true
            status.conditions=conditions.start{[weak self] now in self?.conditionsChanged(now)}
        }
        apply(retryFailed:true)
    }

    public func update(policy:KeepAwakePolicy){self.policy=policy;apply(retryFailed:true)}

    private func conditionsChanged(_ now:PowerConditions){
        guard observing,now != status.conditions else{return}
        let plugged=status.conditions.map{$0.onCharger != now.onCharger} ?? false
        status.conditions=now;apply(retryFailed:plugged)
    }

    /// A failed lid lock is retried when the person acts (request/policy) and when the charger is plugged or
    /// unplugged (a rare event), never on battery percentage or thermal notices, so a missing watcher or
    /// sudoers rule costs nothing while idle and a lock lost over days comes back at the next plug.
    private func apply(retryFailed:Bool){
        let decision=status.conditions.map{KeepAwakeRules.decide(status.requested,$0,policy)} ?? KeepAwakeDecision(effective:.off)
        let lidChanged=decision.lidLock != status.decision.lidLock || (retryFailed && decision.lidLock && isFailed(status.lidLock))
        let changed=decision != status.decision
        status.decision=decision
        // Order: take the stronger hold first, release last, so a mode change never leaves a gap.
        if decision.lidLock{assertion.hold(decision.assertion)}
        if lidChanged{
            status.lidLock=decision.lidLock ? .acquiring : .released
            lidGeneration+=1
            let generation=lidGeneration
            lidLock.set(decision.lidLock){[weak self] state in
                guard let self,generation == self.lidGeneration else{return}
                self.lidStateChanged(state)
            }
        }
        if !decision.lidLock{assertion.hold(decision.assertion)}
        if changed || lidChanged{onChange?(status)}
    }

    private func isFailed(_ state:LidLockState)->Bool{if case .failed=state{return true};return false}

    private func lidStateChanged(_ state:LidLockState){
        guard state != status.lidLock else{return}
        // A late callback from a lock that is no longer wanted must not resurrect it or mark it failed.
        if !status.decision.lidLock,state != .released{return}
        status.lidLock=state;onChange?(status)
    }

    // MARK: Launch recovery

    public static var socketPath:String{
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Deep Work/"+LidLockProtocol.socketName).path
    }

    /// At launch: if SleepDisabled was left at 1 (crash, reboot) and nobody holds the lock, the watcher
    /// forces 0. Reads the flag first, so a clean start costs no connection and no process.
    /// Blocking (a socket round trip at most); call it off the main thread.
    @discardableResult public static func recoverAtLaunch(socketPath:String=KeepAwakeController.socketPath)->Bool{
        guard SleepDisabledSetting.current() != false else{return true}
        return LidLockClient.recover(socketPath:socketPath)
    }

    /// Current global SleepDisabled (nil if unreadable). For status and verification.
    public static func sleepDisabled()->Bool?{SleepDisabledSetting.current()}
}

/// Test access to the socket client without exposing its type.
public enum LidLockClientForTests{public static func make(_ path:String)->LidLocking{LidLockClient(socketPath:path)}}
extension KeepAwakeController{public static func recoverForTests(_ path:String)->Bool{LidLockClient.recover(socketPath:path)}}
