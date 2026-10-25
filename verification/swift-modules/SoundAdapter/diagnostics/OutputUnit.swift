import Foundation
import AudioToolbox

// The callback only writes zero PCM to this process's own output unit.
private let silentRender: AURenderCallback = { context, _, _, _, _, buffers in
    context.assumingMemoryBound(to: UInt32.self).pointee += 1
    if let buffers {
        for buffer in UnsafeMutableAudioBufferListPointer(buffers) {
            if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
        }
    }
    return noErr
}
func outputUnitProbe() throws -> [String: Any] {
    var description = AudioComponentDescription(componentType: kAudioUnitType_Output,
        componentSubType: kAudioUnitSubType_DefaultOutput, componentManufacturer: kAudioUnitManufacturer_Apple,
        componentFlags: 0, componentFlagsMask: 0)
    guard let component = AudioComponentFindNext(nil, &description) else { throw CocoaError(.featureUnsupported) }
    var optional: AudioUnit?
    let created = AudioComponentInstanceNew(component, &optional)
    guard created == noErr, let unit = optional else { return ["created": created, "passed": false] }
    defer { AudioComponentInstanceDispose(unit) }
    let count = UnsafeMutablePointer<UInt32>.allocate(capacity: 1)
    count.initialize(to: 0)
    defer { count.deinitialize(count: 1); count.deallocate() }
    var callback = AURenderCallbackStruct(inputProc: silentRender, inputProcRefCon: UnsafeMutableRawPointer(count))
    let set = AudioUnitSetProperty(unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0,
                                  &callback, UInt32(MemoryLayout.size(ofValue: callback)))
    guard set == noErr else { return ["callbackStatus": set, "passed": false] }
    let initialized = AudioUnitInitialize(unit)
    guard initialized == noErr else { return ["initializeStatus": initialized, "passed": false] }
    defer { AudioUnitUninitialize(unit) }
    let start = AudioOutputUnitStart(unit)
    RunLoop.current.run(until: Date().addingTimeInterval(1))
    let activeDevice = deviceObservation()
    let stop = AudioOutputUnitStop(unit)
    return ["initializeStatus": initialized, "startStatus": start, "stopStatus": stop,
        "renderCallbacks": count.pointee, "activeDevice": activeDevice,
        "passed": start == noErr && count.pointee > 0, "output": "only zero PCM"]
}
