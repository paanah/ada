import AppKit
import CoreAudio


enum Levels {
    typealias ReadLight = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    // Only used with the built-in display.
    static let readLight: ReadLight? = {
        guard let lib = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
              let symbol = dlsym(lib, "DisplayServicesGetBrightness") else { return nil }
        return unsafeBitCast(symbol, to: ReadLight.self)
    }()
    static func brightness(_ id: UInt32) -> Int? {
        var value: Float = 0
        guard let readLight, readLight(id, &value) == 0, (0...1).contains(value) else { return nil }
        return Int((value * 100).rounded())
    }
    static func volume() -> Int? {
        func read<T>(_ id: AudioObjectID, _ key: UInt32, _ scope: UInt32, _ value: inout T, _ channel: UInt32 = 0) -> Bool {
            var address = AudioObjectPropertyAddress(mSelector: key, mScope: scope, mElement: channel)
            var size = UInt32(MemoryLayout<T>.size)
            return withUnsafeMutableBytes(of: &value) {
                AudioObjectGetPropertyData(id, &address, 0, nil, &size, $0.baseAddress!) == noErr
            }
        }
        var id: UInt32 = 0, mute: UInt32 = 0
        let output = kAudioDevicePropertyScopeOutput
        guard read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal, &id), id != 0 else { return nil }
        if read(id, kAudioDevicePropertyMute, output, &mute), mute != 0 { return 0 }
        var value: Float = 0
        guard read(id, kAudioDevicePropertyVolumeScalar, output, &value) ||
              read(id, kAudioDevicePropertyVolumeScalar, output, &value, 1),
              (0...1).contains(value) else { return nil }
        return Int((value * 100).rounded())
    }
}

@MainActor final class Meters: ObservableObject {
    let controls = Controls()
    @Published var controlling = false
    @Published var custom = !UserDefaults.standard.bool(forKey:"systemHUD") {
        didSet {
            UserDefaults.standard.set(!custom,forKey:"systemHUD")
            controls.configure(self)
        }
    }
    @Published var sound: Int?
    @Published var light: Int?
    @Published var flash: String?
    var display: UInt32?
    private var fade: Task<Void, Never>?
    func start(live: Bool) {
        if live { controls.configure(self) }
        Task {
            var tick = 0
            while !Task.isCancelled {
                let id = display
                if live && tick % 8 == 0 && custom && AXIsProcessTrusted() != controlling {
                    controls.configure(self)
                }
                let (s, l) = await Task.detached(priority: .utility) {
                    (Levels.volume(), id.flatMap(Levels.brightness))
                }.value

                if sound != s {
                    if sound != nil && s != nil { notify("sound") }
                    sound = s
                }
                if id == display && light != l {
                    if light != nil && l != nil { notify("light") }
                    light = l
                }
                tick += 1
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }
    func notify(_ kind: String) {
        flash = kind
        fade?.cancel()
        fade = Task {
            try? await Task.sleep(for: .milliseconds(1400))
            if !Task.isCancelled { flash = nil }
        }
    }
}
