import Foundation
import IOKit.pwr_mgt

/// Holds at most one IOKit power assertion. The assertion belongs to this process: macOS drops it
/// when Deep Work exits or dies, so nothing outlives the app. No caffeinate, no child process.
final class SystemPowerAssertion:PowerAssertionHolding{
    private var id:IOPMAssertionID=0
    private(set) var held:KeepAwakeAssertion?
    private let name:String
    init(name:String="Deep Work: mantener despierto"){self.name=name}
    deinit{release()}

    @discardableResult func hold(_ kind:KeepAwakeAssertion?)->Bool{
        if kind == held{return true}
        // Take the new assertion before dropping the old one: never a gap where the Mac may sleep.
        var next:IOPMAssertionID=0
        if let kind{
            let type=kind == .preventDisplaySleep ? kIOPMAssertionTypePreventUserIdleDisplaySleep : kIOPMAssertionTypePreventUserIdleSystemSleep
            guard IOPMAssertionCreateWithName(type as CFString,IOPMAssertionLevel(kIOPMAssertionLevelOn),name as CFString,&next) == kIOReturnSuccess else{return false}
        }
        release();id=next;held=kind
        return true
    }

    private func release(){
        if id != 0{IOPMAssertionRelease(id);id=0}
        held=nil
    }
}
