import CoreAudio
import AppKit

struct AudioSource: Equatable {
    let bundle: String
    let pid: Int32?
    @available(macOS 14.2, *)
    func outputs() -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(mSelector:kAudioHardwarePropertyProcessObjectList,
            mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
        var bytes: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system,&address,0,nil,&bytes) == noErr, bytes > 0 else { return [] }
        var ids = [AudioObjectID](repeating:0,count:Int(bytes)/4)
        guard AudioObjectGetPropertyData(system,&address,0,nil,&bytes,&ids) == noErr else { return [] }
        return ids.prefix(Int(bytes)/4).filter { id in
            var size: UInt32 = 4, running: UInt32 = 0
            address.mSelector = kAudioProcessPropertyIsRunningOutput
            guard AudioObjectGetPropertyData(id,&address,0,nil,&size,&running) == noErr, running != 0 else { return false }
            var process: pid_t = 0
            address.mSelector = kAudioProcessPropertyPID
            guard AudioObjectGetPropertyData(id,&address,0,nil,&size,&process) == noErr, process > 0 else { return false }
            if process == pid { return true }
            address.mSelector = kAudioProcessPropertyBundleID
            size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            var value: Unmanaged<CFString>?
            if AudioObjectGetPropertyData(id,&address,0,nil,&size,&value) == noErr,
               let name = value?.takeRetainedValue() as String?,
               name == bundle || name.hasPrefix(bundle + ".helper") { return true }
            guard let root = NSWorkspace.shared.urlForApplication(withBundleIdentifier:bundle),
                  let exe = NSRunningApplication(processIdentifier:process)?.executableURL else { return false }
            return exe.path.hasPrefix(root.path+"/Contents/")
        }.sorted()
    }
}
