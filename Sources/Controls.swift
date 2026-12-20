import AppKit
import CoreAudio

extension Levels {
    typealias SetLight = @convention(c) (UInt32, Float) -> Int32
    static let setLight: SetLight? = {
        guard let lib = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
              let symbol = dlsym(lib, "DisplayServicesSetBrightness") else { return nil }
        return unsafeBitCast(symbol, to: SetLight.self)
    }()
    static func step(_ value: Float, up: Bool, fine: Bool) -> Float {
        min(1, max(0, value + (up ? 1 : -1) / (fine ? 64 : 16)))
    }
    static func adjustSound(_ key: Int, fine: Bool) -> Int? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        var device: UInt32 = 0, size: UInt32 = 4
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr, device != 0 else { return nil }
        address.mScope = kAudioDevicePropertyScopeOutput
        address.mSelector = kAudioDevicePropertyMute
        let muteAddress = address
        var muted: UInt32 = 0
        let canReadMute = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &muted) == noErr
        if key == 7 {
            guard canReadMute else { return nil }
            muted = muted == 0 ? 1 : 0
            guard AudioObjectSetPropertyData(device, &address, 0, nil, size, &muted) == noErr else { return nil }
            return muted == 1 ? 0 : volume()
        }
        address.mSelector = kAudioDevicePropertyVolumeScalar
        var level: Float = 0
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &level) == noErr, level.isFinite else { return nil }
        level = step(level, up: key == 0, fine: fine)
        guard AudioObjectSetPropertyData(device, &address, 0, nil, size, &level) == noErr else { return nil }
        if muted != 0 {
            address = muteAddress
            muted = 0
            _ = AudioObjectSetPropertyData(device, &address, 0, nil, size, &muted)
        }
        return Int((level * 100).rounded())
    }
}

@MainActor final class Controls {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var held = Set<Int>()
    weak var meters: Meters?
    func configure(_ meters: Meters) {
        self.meters = meters
        if let tap { CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        held.removeAll()
        meters.controlling = false
        guard meters.custom, AXIsProcessTrusted() else { return }
        // Only system-defined events. Ordinary keyboard input is never requested.
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
            options: .defaultTap, eventsOfInterest: 1 << NSEvent.EventType.systemDefined.rawValue,
            callback: { _, type, event, context in
                let handled = MainActor.assumeIsolated {
                    let controls = Unmanaged<Controls>.fromOpaque(context!).takeUnretainedValue()
                    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                        if let tap = controls.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                        return false
                    }
                    return controls.handle(event)
                }
                return handled ? nil : Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap, let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else { return }
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        meters.controlling = CGEvent.tapIsEnabled(tap: tap)
    }
    private func handle(_ event: CGEvent) -> Bool {
        guard let meters, let e = NSEvent(cgEvent: event), e.type == .systemDefined, e.subtype.rawValue == 8 else { return false }
        let key = (e.data1 >> 16) & 65535
        let phase = (e.data1 >> 8) & 255
        guard [0,1,2,3,7].contains(key) else { return false }
        if phase == 11 { return held.remove(key) != nil }
        let fine = e.modifierFlags.contains([.option,.shift])
        guard phase == 10, !e.modifierFlags.contains(.option) || fine,
              e.modifierFlags.intersection([.command,.control]).isEmpty else { return false }
        if key == 7 && held.contains(key) { return true }
        if key == 2 || key == 3 {
            guard let id = meters.display, let read = Levels.readLight, let write = Levels.setLight else { return false }
            var current: Float = 0
            guard read(id,&current) == 0, current.isFinite else { return false }
            let level = Levels.step(current, up: key == 2, fine: fine)
            guard write(id,level) == 0 else { return false }
            meters.light = Int((level*100).rounded())
            meters.notify("light")
        } else {
            guard let value = Levels.adjustSound(key, fine: fine) else { return false }
            meters.sound = value
            meters.notify("sound")
        }
        held.insert(key)
        return true
    }
}

@MainActor func requestControls() {
    _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
}
