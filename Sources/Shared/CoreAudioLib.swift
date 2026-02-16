// CoreAudioLib.swift — Core Audio utilities (extracted from main.swift)
import Foundation
import CoreAudio
import AudioToolbox

typealias AOID = AudioObjectID
typealias ADID = AudioDeviceID

func log(_ s: String) {
    fputs("[syncvold] \(s)\n", stderr)
}

struct AudioDev: Hashable {
    let id: ADID
    let name: String
    let uid: String
    let hasOutput: Bool
}

final class CoreAudioCtl {
    static let shared = CoreAudioCtl()
    
    func allDevices() -> [AudioDev] {
        var a = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var sz: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &sz) == noErr else { return [] }
        
        let n = Int(sz) / MemoryLayout<AOID>.size
        var ids = [AOID](repeating: 0, count: n)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &sz, &ids) == noErr else { return [] }
        
        return ids.compactMap { id in
            let name = getString(id: id, sel: kAudioObjectPropertyName) ?? "Unknown"
            let uid = getString(id: id, sel: kAudioDevicePropertyDeviceUID) ?? "\(id)"
            return AudioDev(id: id, name: name, uid: uid, hasOutput: hasOutput(id: id))
        }
    }
    
    func defaultOutput() -> ADID? {
        var d = ADID(0), sz = UInt32(MemoryLayout<ADID>.size)
        var a = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &sz, &d) == noErr else { return nil }
        return d
    }
    
    func readVolume(device: ADID) -> Float? {
        if let v = readV(device: device, chan: kAudioObjectPropertyElementMain) { return v }
        let l = readV(device: device, chan: 1), r = readV(device: device, chan: 2)
        if let l, let r { return (l + r) / 2 }
        return l ?? r
    }
    
    func setVolume(device: ADID, value: Float) {
        let v = max(0, min(1, value))
        if setV(device: device, chan: kAudioObjectPropertyElementMain, value: v) { return }
        _ = setV(device: device, chan: 1, value: v)
        _ = setV(device: device, chan: 2, value: v)
    }
    
    private func hasOutput(id: AOID) -> Bool {
        var a = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var sz: UInt32 = 0
        if AudioObjectGetPropertyDataSize(id, &a, 0, nil, &sz) != noErr || sz == 0 { return false }
        
        let p = UnsafeMutablePointer<AudioBufferList>.allocate(capacity: Int(sz))
        defer { p.deallocate() }
        
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &sz, p) == noErr else { return false }
        return UnsafeMutableAudioBufferListPointer(p).reduce(0) { $0 + Int($1.mNumberChannels) } > 0
    }
    
    private func getString(id: AOID, sel: AudioObjectPropertySelector) -> String? {
        var a = AudioObjectPropertyAddress(
            mSelector: sel,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var sz: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &a, 0, nil, &sz) == noErr else { return nil }
        
        var s: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &sz, &s) == noErr, let str = s?.takeRetainedValue() else { return nil }
        return str as String
    }
    
    private func readV(device: ADID, chan: UInt32) -> Float? {
        var a = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: chan
        )
        var v = Float32(0), sz = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(device, &a, 0, nil, &sz, &v) == noErr ? Float(v) : nil
    }
    
    private func setV(device: ADID, chan: UInt32, value: Float) -> Bool {
        var a = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: chan
        )
        var set: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(device, &a, &set) == noErr, set.boolValue else { return false }
        
        var v = Float32(value), sz = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectSetPropertyData(device, &a, 0, nil, sz, &v) == noErr
    }
}
