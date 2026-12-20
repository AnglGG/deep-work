import Foundation

/// Reads the global SleepDisabled flag without launching `pmset`: IOPMCopySystemPowerSettings is
/// exported by IOKit but not declared in the public headers, so it is resolved once with dlsym.
enum SleepDisabledSetting{
    private typealias Copy=@convention(c)()->Unmanaged<CFDictionary>?
    private static let copy:Copy?={
        guard let handle=dlopen("/System/Library/Frameworks/IOKit.framework/IOKit",RTLD_LAZY|RTLD_NOLOAD) ?? dlopen("/System/Library/Frameworks/IOKit.framework/IOKit",RTLD_LAZY),
              let symbol=dlsym(handle,"IOPMCopySystemPowerSettings") else{return nil}
        return unsafeBitCast(symbol,to:Copy.self)
    }()

    /// nil when the value cannot be read (then callers assume it may be set).
    static func current()->Bool?{
        guard let copy,let settings=copy()?.takeRetainedValue() as? [String:Any] else{return nil}
        guard let value=settings["SleepDisabled"] else{return false}
        return (value as? Bool) ?? ((value as? Int).map{$0 != 0} ?? true)
    }
}
