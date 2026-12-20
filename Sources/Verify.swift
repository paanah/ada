import AppKit

extension Ada {
    // Only explicit diagnostic launches emit status. Never log track or clipboard contents.
    func report(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
    }

    func verifyLive() async {
        report("running \(ProcessInfo.processInfo.processIdentifier) clipboardEnabled=\(model.enabled)")
        Task {
            var textID: UUID?
            let image = Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")
            for _ in 0..<1800 {
                if let clip = model.history.items.first {
                    if textID == nil && clip.text == "Ada-check-9B8E-clipboard" {
                        textID = clip.id
                        report("External clipboard text received")
                    } else if let textID, clip.png == image, clip.preview != nil {
                        report("External clipboard image received and decoded")
                        model.history.delete(textID)
                        model.history.delete(clip.id)
                        break
                    }
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        let player = model.player
        func issue(_ command: Player.Command) async -> Bool {
            player.run(command)
            for _ in 0..<600 where player.busy { try? await Task.sleep(for: .milliseconds(100)) }
            report("\(command) busy=\(player.busy) playing=\(player.playing) track=\(!player.title.isEmpty) status=\(player.message)")
            return !player.busy && (player.message.isEmpty || player.title.isEmpty && player.message.contains("Choose a track"))
        }
        guard await issue(.refresh) else { return }
        let startedPlaying = player.playing
        guard await issue(.toggle) else { return }
        try? await Task.sleep(for: .milliseconds(700))
        _ = await issue(.refresh)
        if player.playing != startedPlaying {
            _ = await issue(.toggle)
            _ = await issue(.refresh)
            report("music restored=\(player.playing == startedPlaying)")
        }
    }
}

extension Ada {
    // Seek only inside our local test movie. Other media is observed without commands.
    func checkMedia() async {
        let p = model.player
        for i in 0..<90 {
            try? await Task.sleep(for: .milliseconds(1000))
            if i == 0 { report("stream=\(p.stream?.isRunning == true) active=\(!p.mediaID.isEmpty) timeline=\(p.seekable)") }
            guard p.title.contains("Ada-Media-Check"), p.duration > 15, p.duration < 17 else { continue }
            report("test movie playing=\(p.playing) seekable=\(p.seekable) artwork=\(p.artwork != nil)")
            guard p.playing && p.seekable else { continue }
            var peak: CGFloat = 0
            for _ in 0..<20 {
                try? await Task.sleep(for:.milliseconds(50))
                peak = max(peak,p.wave.levels.max() ?? 0)
            }
            guard p.title.contains("Ada-Media-Check") else { return }
            report("wave peak=\(peak) failure=\(p.wave.failed)")
            p.seek(9)
            try? await Task.sleep(for:.milliseconds(1500))
            report("after seek=\(p.position())")
            return
        }
    }
}

extension Ada {
    func checkBrowser() async {
        let p = model.player
        for i in 0..<300 {
            try? await Task.sleep(for:.seconds(1))
            if i == 0 { report("stream ready=\(p.stream?.isRunning == true)") }
            if p.mediaID == "app.zen-browser.zen" || p.mediaID == "com.google.Chrome" || (p.playing && i % 5 == 0) {
                report("t=\(i) next=\(p.nextStatus) trusted=\(AXIsProcessTrusted()) duration=\(p.duration) position=\(p.position()) seekable=\(p.seekable) browser=\(p.mediaID) background=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier != p.mediaID) playing=\(p.playing) cover=\(p.artwork != nil) status=\(p.coverStatus) outputs=\(p.wave.outputCount) peak=\(p.wave.levels.max() ?? 0) failed=\(p.wave.failed) width=\(panel.frame.width)")
            }
        }
    }
}
