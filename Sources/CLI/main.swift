// Sources/CLI/main.swift — syncvold CLI (Ventura/Sonoma, media keys + follow)
import Foundation
import CoreAudio
import AudioToolbox
import Cocoa
import CoreGraphics

typealias AOID = AudioObjectID; typealias ADID = AudioDeviceID
func log(_ s:String){fputs("[syncvold] \(s)\n",stderr)}

struct AudioDev:Hashable{let id:ADID;let name:String;let uid:String;let hasOutput:Bool}

final class CoreAudioCtl{
    static let shared = CoreAudioCtl()
    func allDevices()->[AudioDev]{
        var a=AudioObjectPropertyAddress(mSelector:kAudioHardwarePropertyDevices,mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
        var sz:UInt32=0; guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject),&a,0,nil,&sz)==noErr else{return[]}
        let n=Int(sz)/MemoryLayout<AOID>.size; var ids=[AOID](repeating:0,count:n)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),&a,0,nil,&sz,&ids)==noErr else{return[]}
        return ids.compactMap{ id in
            let name=getString(id:id,sel:kAudioObjectPropertyName) ?? "Unknown"
            let uid=getString(id:id,sel:kAudioDevicePropertyDeviceUID) ?? "\(id)"
            return AudioDev(id:id,name:name,uid:uid,hasOutput:hasOutput(id:id))
        }
    }
    func defaultOutput()->ADID?{
        var d=ADID(0),sz=UInt32(MemoryLayout<ADID>.size)
        var a=AudioObjectPropertyAddress(mSelector:kAudioHardwarePropertyDefaultOutputDevice,mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),&a,0,nil,&sz,&d)==noErr else {return nil}; return d
    }
    func readVolume(device:ADID)->Float?{
        if let v=readV(device:device,chan:kAudioObjectPropertyElementMain){return v}
        let l=readV(device:device,chan:1), r=readV(device:device,chan:2)
        if let l, let r {return (l+r)/2}; return l ?? r
    }
    func setVolume(device:ADID,value:Float){
        let v=max(0,min(1,value)); if setV(device:device,chan:kAudioObjectPropertyElementMain,value:v){return}
        _=setV(device:device,chan:1,value:v); _=setV(device:device,chan:2,value:v)
    }
    private func hasOutput(id:AOID)->Bool{
        var a=AudioObjectPropertyAddress(mSelector:kAudioDevicePropertyStreamConfiguration,mScope:kAudioDevicePropertyScopeOutput,mElement:kAudioObjectPropertyElementMain)
        var sz:UInt32=0; if AudioObjectGetPropertyDataSize(id,&a,0,nil,&sz) != noErr || sz==0 {return false}
        let p=UnsafeMutablePointer<AudioBufferList>.allocate(capacity:Int(sz)); defer{p.deallocate()}
        guard AudioObjectGetPropertyData(id,&a,0,nil,&sz,p)==noErr else{return false}
        return UnsafeMutableAudioBufferListPointer(p).reduce(0){$0+Int($1.mNumberChannels)}>0
    }
    private func getString(id:AOID,sel:AudioObjectPropertySelector)->String?{
        var a=AudioObjectPropertyAddress(mSelector:sel,mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
        var sz:UInt32=0; guard AudioObjectGetPropertyDataSize(id,&a,0,nil,&sz)==noErr else{return nil}
        var s:Unmanaged<CFString>?; guard AudioObjectGetPropertyData(id,&a,0,nil,&sz,&s)==noErr, let str=s?.takeRetainedValue() else{return nil}; return str as String
    }
    private func readV(device:ADID,chan:UInt32)->Float?{
        var a=AudioObjectPropertyAddress(mSelector:kAudioDevicePropertyVolumeScalar,mScope:kAudioDevicePropertyScopeOutput,mElement:chan)
        var v=Float32(0), sz=UInt32(MemoryLayout<Float32>.size); return AudioObjectGetPropertyData(device,&a,0,nil,&sz,&v)==noErr ? Float(v):nil
    }
    private func setV(device:ADID,chan:UInt32,value:Float)->Bool{
        var a=AudioObjectPropertyAddress(mSelector:kAudioDevicePropertyVolumeScalar,mScope:kAudioDevicePropertyScopeOutput,mElement:chan)
        var set:DarwinBoolean=false; guard AudioObjectIsPropertySettable(device,&a,&set)==noErr, set.boolValue else {return false}
        var v=Float32(value), sz=UInt32(MemoryLayout<Float32>.size); return AudioObjectSetPropertyData(device,&a,0,nil,sz,&v)==noErr
    }
}

let kSystemDefined=CGEventType(rawValue:14)!
let NX_UP:Int64=0, NX_DOWN:Int64=1, NX_MUTE:Int64=7
var gTargets:[AudioDev]=[]; var gLevel:Float=0.6; var gStep:Float=0.05
@inline(__always) func push(_ v:Float){ for t in gTargets { CoreAudioCtl.shared.setVolume(device:t.id,value:v) } }
func mediaKeyCallback(_ proxy:CGEventTapProxy,_ type:CGEventType,_ event:CGEvent,_ refcon:UnsafeMutableRawPointer?)->Unmanaged<CGEvent>?{
    if type.rawValue != kSystemDefined.rawValue { return Unmanaged.passUnretained(event) }
    if let e=NSEvent(cgEvent:event), e.type == .systemDefined {
        let d=e.data1; let code=((d & 0xFFFF0000)>>16); let flags=(d & 0x0000FFFF); let state=((flags & 0xFF00)>>8); let down=(state==0xA)
        if down {
            if code==NX_UP { gLevel=min(gLevel+gStep,1.0); push(gLevel) }
            else if code==NX_DOWN { gLevel=max(gLevel-gStep,0.0); push(gLevel) }
            else if code==NX_MUTE { gLevel=0.0; push(gLevel) }
        }
    }
    return Unmanaged.passUnretained(event)
}

struct Config{var targets:[String]=[];var follow=true;var keys=false;var step:Float=0.05}
func parse()->Config{
    var c=Config(); var i=1; let args=CommandLine.arguments
    while i<args.count {
        let a=args[i]
        if a=="--targets", i+1<args.count { c.targets=args[i+1].split(separator:",").map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}; i+=1 }
        else if a=="--follow" { c.follow=true }
        else if a=="--no-follow" { c.follow=false }
        else if a=="--keys" { c.keys=true }
        else if a=="--step", i+1<args.count { c.step=Float(args[i+1]) ?? 0.05; i+=1 }
        else if a=="--list" {
            CoreAudioCtl.shared.allDevices().filter{$0.hasOutput}.forEach{print("- \($0.name) | uid=\($0.uid)")} ; exit(0)
        } else if a=="--help" || a=="-h" { print("usage: --targets \"A,B\" [--keys --step 0.05|--follow]"); exit(0) }
        i+=1
    }
    return c
}

let cfg=parse()
let all=CoreAudioCtl.shared.allDevices().filter{$0.hasOutput}
let targets=all.filter{ d in cfg.targets.isEmpty ? false : cfg.targets.contains{ key in let k=key.lowercased(); return d.name.lowercased().contains(k)||d.uid.lowercased().contains(k)}}
guard !targets.isEmpty else { log("No targets matched. Run ./syncvold --list and use exact names."); exit(1) }
gTargets=targets; gStep=max(0.005,min(0.25,cfg.step))

func syncOnce(){ if let def=CoreAudioCtl.shared.defaultOutput(), let v=CoreAudioCtl.shared.readVolume(device:def) { gLevel=v; push(v) } }

if cfg.follow {
    log("Mode: FOLLOW"); syncOnce()
    var a=AudioObjectPropertyAddress(mSelector:kAudioHardwarePropertyDefaultOutputDevice,mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
    AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject),&a,DispatchQueue.main){_,_ in syncOnce()}
    if let def=CoreAudioCtl.shared.defaultOutput(){
        var v=AudioObjectPropertyAddress(mSelector:kAudioDevicePropertyVolumeScalar,mScope:kAudioDevicePropertyScopeOutput,mElement:kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(def,&v,DispatchQueue.main){_,_ in syncOnce()}
    }
}

if cfg.keys {
    log("Mode: KEYS step \(gStep)")
    if let def=CoreAudioCtl.shared.defaultOutput(), let v=CoreAudioCtl.shared.readVolume(device:def){gLevel=v}; push(gLevel)
    let mask=CGEventMask(1 << kSystemDefined.rawValue)
    if let tap=CGEvent.tapCreate(tap:.cghidEventTap,place:.headInsertEventTap,options:.listenOnly,eventsOfInterest:mask,callback:mediaKeyCallback,userInfo:nil){
        let src=CFMachPortCreateRunLoopSource(kCFAllocatorDefault,tap,0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(),src,.commonModes); CGEvent.tapEnable(tap:tap,enable:true)
    } else { log("Cannot create media key tap. Allow Accessibility and retry.") }
}

log("Targets: \(targets.map{$0.name}.joined(separator:", "))"); RunLoop.current.run()
