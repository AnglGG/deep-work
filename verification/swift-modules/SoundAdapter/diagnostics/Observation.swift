import Foundation
import CoreAudio

func read<T>(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector,
             _ initial: T, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [String: Any] {
    var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    var value = initial, size = UInt32(MemoryLayout<T>.size)
    let status = withUnsafeMutableBytes(of: &value) {
        AudioObjectGetPropertyData(id, &address, 0, nil, &size, $0.baseAddress!)
    }
    return ["status": status, "value": value]
}
func deviceObservation() -> [String: Any] {
    let output = read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, AudioDeviceID(0))
    let id = output["value"] as! AudioDeviceID
    var time = AudioTimeStamp()
    let status = AudioDeviceGetCurrentTime(id, &time)
    return ["defaultOutput": output,
        "alive": read(id, kAudioDevicePropertyDeviceIsAlive, UInt32(0)),
        "running": read(id, kAudioDevicePropertyDeviceIsRunningSomewhere, UInt32(0)),
        "nominalRate": read(id, kAudioDevicePropertyNominalSampleRate, Float64(0)),
        "actualRate": read(id, kAudioDevicePropertyActualSampleRate, Float64(0)),
        "bufferFrames": read(id, kAudioDevicePropertyBufferFrameSize, UInt32(0)),
        "hogPID": read(id, kAudioDevicePropertyHogMode, Int32(0)),
        "timestamp": ["status": status, "sampleTime": time.mSampleTime, "hostTime": time.mHostTime,
                      "flags": time.mFlags.rawValue],
        "uptime": ProcessInfo.processInfo.systemUptime]
}
func silence(rate: Int, channels: Int) -> Data {
    let frames = rate * 2, bytes = frames * channels * 2
    var data = Data()
    func text(_ s: String) { data.append(contentsOf: s.utf8) }
    func u16(_ v: UInt16) { var v = v.littleEndian; withUnsafeBytes(of: &v) { data.append(contentsOf: $0) } }
    func u32(_ v: UInt32) { var v = v.littleEndian; withUnsafeBytes(of: &v) { data.append(contentsOf: $0) } }
    text("RIFF"); u32(UInt32(36 + bytes)); text("WAVEfmt "); u32(16)
    u16(1); u16(UInt16(channels)); u32(UInt32(rate)); u32(UInt32(rate * channels * 2))
    u16(UInt16(channels * 2)); u16(16); text("data"); u32(UInt32(bytes))
    data.append(Data(repeating: 0, count: bytes))
    return data
}

final class PlayResult: @unchecked Sendable {
    private let lock = NSLock()
    private var finished = false, played = false
    var done: Bool { lock.lock(); defer { lock.unlock() }; return finished }
    var value: Bool { lock.lock(); defer { lock.unlock() }; return played }
    func finish(_ value: Bool) { lock.lock(); defer { lock.unlock() }; played = value; finished = true }
}
