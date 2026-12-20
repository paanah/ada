import AppKit
import CoreAudio

// Only five rolling levels cross the audio thread boundary.
final class Amplitudes: @unchecked Sendable {
    private let lock = NSLock()
    private var peaks = SIMD8<Float>.zero
    private var previous = SIMD8<Float>.zero
    private var stamp: Double = 0
    func receive(_ input: UnsafePointer<AudioBufferList>) {
        let b = input.pointee.mBuffers
        let stride = max(1, Int(b.mNumberChannels))
        let count = Int(b.mDataByteSize)/4
        guard count >= stride * 5, let raw = b.mData else { return }
        let samples = raw.assumingMemoryBound(to: Float.self)
        var values = SIMD8<Float>.zero
        var i = 0
        while i < count {
            let index = min(4, i*5/count)
            values[index] = max(values[index], abs(samples[i]))
            i += stride
        }
        if lock.try() {
            peaks = values
            stamp = CACurrentMediaTime()
            lock.unlock()
        }
    }
    func read() -> [CGFloat] {
        lock.lock()
        let input = CACurrentMediaTime()-stamp < 0.12 ? peaks : .zero
        lock.unlock()
        return (0..<5).map { i in
            let target = min(1,log1p(160*input[i])/4.4)
            previous[i] = max(target,previous[i]*0.74)
            return CGFloat(previous[i])
        }
    }
}

@available(macOS 14.2, *)
private final class OutputTap {
    var tap: AudioObjectID = 0
    var device: AudioObjectID = 0
    var io: AudioDeviceIOProcID?
    let peaks = Amplitudes()
    func begin(_ ids:[AudioObjectID]) -> Bool {
        guard !ids.isEmpty else { return false }
        let desc = CATapDescription(stereoMixdownOfProcesses:ids)
        desc.name = "Ada"
        desc.isPrivate = true
        desc.muteBehavior = .unmuted
        guard AudioHardwareCreateProcessTap(desc,&tap) == noErr else { return false }
        let config: [String:Any] = [
            kAudioAggregateDeviceNameKey:"Ada",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey:true,
            kAudioAggregateDeviceTapAutoStartKey:true,
            kAudioAggregateDeviceTapListKey:[[kAudioSubTapUIDKey:desc.uuid.uuidString]]
        ]
        guard AudioHardwareCreateAggregateDevice(config as CFDictionary,&device) == noErr else { return false }
        let sink = peaks
        guard AudioDeviceCreateIOProcIDWithBlock(&io,device,nil,{ _, input, _, _, _ in
            sink.receive(input)
        }) == noErr else { return false }
        return AudioDeviceStart(device,io) == noErr
    }
    deinit {
        if let io { AudioDeviceStop(device,io); AudioDeviceDestroyIOProcID(device,io) }
        if device != 0 { AudioHardwareDestroyAggregateDevice(device) }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap) }
    }
}

@MainActor final class Wave: ObservableObject {
    @Published var levels = Array(repeating:CGFloat(0), count:5)
    @Published var failed = false
    private var task: Task<Void,Never>?
    private(set) var source: AudioSource?
    private(set) var outputCount = 0
    func select(_ next: AudioSource?) {
        guard source != next else { return }
        source = next
        task?.cancel()
        task = nil
        outputCount = 0
        levels = Array(repeating:0,count:5)
        failed = false
        guard let next else { return }
        guard #available(macOS 14.2, *) else { failed = true; return }
        task = Task {
            try? await Task.sleep(for:.milliseconds(100))
            var output: OutputTap?
            var selected: [AudioObjectID] = []
            var check = 0
            while !Task.isCancelled {
                if check == 0 {
                    let ids = next.outputs()
                    if ids != selected || output == nil {
                        output = nil
                        selected = ids
                        outputCount = ids.count
                        levels = Array(repeating:0,count:5)
                        if !ids.isEmpty {
                            let candidate = OutputTap()
                            if candidate.begin(ids) { output = candidate }
                            failed = output == nil
                        }
                    }
                }
                if let output {
                    let current = output.peaks.read()
                    if current != levels { levels = current }
                    check = (check + 1) % 30
                }
                try? await Task.sleep(for:.milliseconds(output == nil ? (failed ? 3000 : 350) : 33))
            }
        }
    }
}
