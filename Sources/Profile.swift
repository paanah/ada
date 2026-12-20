import SwiftUI

@MainActor enum Profile {
    static let active = CommandLine.arguments.contains("--profile")
    static var samples: [(Double, CGRect)] = []
    static func record(_ rect: CGRect, time: Double) {
        if samples.last?.1 != rect { samples.append((time,rect)) }
    }
    static func memory() -> Double {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / 4)
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        return Double(info.resident_size)/1048576
    }
}
extension Ada {
    @objc func sampleFrame(_ sender: CADisplayLink) {
        let visible = aperture.presentation() ?? aperture
        Profile.record(visible.frame, time: sender.timestamp)
    }
    func benchmark() async {
        let link = panel.contentView!.displayLink(target: self, selector: #selector(sampleFrame(_:)))

        func wait(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
        func reportUsage(_ label: String, _ start: Double, _ cpu: clock_t) {
            let percent = 100 * Double(clock()-cpu) / Double(CLOCKS_PER_SEC) / (CACurrentMediaTime()-start)
            print(label, "CPU",percent,"RSS MiB",Profile.memory())
        }
        print("max Hz",panel.screen?.maximumFramesPerSecond ?? 0)
        for n in 1...4 { model.history.add(Clip(text:"Ada \(n)",png:nil,preview:nil)) }
        await wait(800)
        let idle = CACurrentMediaTime(), idleCPU = clock()
        await wait(5500)
        reportUsage("idle",idle,idleCPU)
        link.add(to: .main, forMode: .common)
        let start = CACurrentMediaTime(), cpu = clock()
        for i in 0..<12 {
            Profile.samples = []
            let opening = i.isMultiple(of: 2)
            if opening { expand() } else { collapse() }
            await wait(600)

            let s = Profile.samples.filter { $0.1.width > model.compactWidth+0.5 && $0.1.width < model.fullWidth-0.5 }
            if let a = s.first, let b = s.last, b.0 > a.0 {
                let intervals = zip(s,s.dropFirst()).map { ($1.0-$0.0)*1000 }
                print(i,"frames",s.count,"fps",Double(s.count-1)/(b.0-a.0),"worst ms",intervals.max() ?? 0,"drift",s.map { abs($0.1.midX-model.fullWidth/2) }.max() ?? 0)
            } else { print(i,"no frames",Profile.samples.count) }
        }
        reportUsage("cycles",start,cpu)
        link.invalidate()
        NSApp.terminate(nil)
    }
}
