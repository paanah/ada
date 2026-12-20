import AppKit

@MainActor final class Player: NSObject, ObservableObject {
    enum Source: String, CaseIterable {
        case apple = "Music", spotify = "Spotify"
        var id: String { self == .apple ? "com.apple.Music" : "com.spotify.client" }
        var installed: Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil }
    }
    enum Command: String { case previous = "previous track", toggle = "playpause", next = "next track", refresh = "" }
    @Published var source = Source.apple
    var stream: Process?
    var stopping = false
    var coverJob: Task<Void,Never>?
    var coverStatus = "none"
    var mediaID = ""
    var nextStatus = "idle"
    var nextSupported: Bool?
    var mediaRevision: UInt = 0
    var hasElapsed = false, skipBlocked = false
    var anchor = 0.0, speed = 0.0
    var stamp = Date()
    @Published var seekable = false
    @Published var duration = 0.0
    @Published var artwork: NSImage?
    @Published var sourceIcon: NSImage?
    @Published var appName = ""
    var label: String { appName.isEmpty ? (source == .apple ? "Apple Music" : "Spotify") : appName }
    let wave = Wave()
    var live = false
    var mediaPID: Int32?
    func syncWave() {
        let target = AudioSource(bundle:mediaID.isEmpty ? source.id : mediaID,pid:mediaPID)
        wave.select(live && playing && visualize ? target : nil)
    }
    // Consent lasts only for uninterrupted playback of the current item.
    @Published var visualize = false {
        didSet { syncWave() }
    }
    @Published var title = "" {
        didSet { if oldValue != title && visualize { visualize = false } }
    }
    @Published var artist = ""
    @Published var playing = false {
        didSet {
            if !playing && visualize { visualize = false }
            else { syncWave() }
        }
    }
    @Published var busy = false
    @Published var message = ""
    func reset() {
        coverJob?.cancel()
        coverJob = nil
        mediaRevision &+= 1
        hasElapsed = false
        skipBlocked = false
        mediaID = ""
        mediaPID = nil
        artwork = nil
        sourceIcon = nil
        appName = ""
        duration = 0
        speed = 0
        anchor = 0
        seekable = false
        title = ""
        artist = ""
        message = ""
        playing = false
    }
    func start() {
        live = true
        listen()
        if !NSRunningApplication.runningApplications(withBundleIdentifier: Source.spotify.id).isEmpty { source = .spotify }
        for name in ["com.apple.Music.playerInfo", "com.spotify.client.PlaybackStateChanged"] {
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(changed), name: .init(name), object: nil)
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(terminated), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
    }
    @objc func terminated(_ note: Notification) {
        if mediaID.isEmpty, (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == source.id { reset() }
    }
    @objc func changed(_ note: Notification) {
        guard mediaID.isEmpty, note.name.rawValue.hasPrefix(source.id), let data = note.userInfo else { return }
        let state = data["Player State"] as? String
        if state == "Stopped" { reset(); return }
        playing = state == "Playing"
        title = data["Name"] as? String ?? ""
        artist = data["Artist"] as? String ?? ""
        message = ""
    }
    nonisolated static func script(_ name: String, _ action: String) -> String {
        """
        tell application "\(name)"
            with timeout of 5 seconds
                \(action)
                delay 0.15
                set mode to (player state as text)
                try
                    return mode & linefeed & (name of current track) & linefeed & (artist of current track)
                on error
                    return mode
                end try
            end timeout
        end tell
        """
    }
    func run(_ command: Command) {
        if !mediaID.isEmpty {
            if command == .refresh { refreshRemote(); return }
            if command == .next, mediaID == "app.zen-browser.zen" { nextInZen(); return }
            let code = command == .toggle ? (playing ? "1" : "0") : command == .next ? "4" : "5"
            Task {
                if await Remote.send(["send",code]) { return }
                if command == .toggle, await Remote.send(["send","2"]) { return }
                message = "The app did not accept this command."
            }
            return
        }
        scriptAction(command.rawValue)
    }
    func scriptAction(_ action: String) {
        guard !busy else { return }
        busy = true
        let name = source.rawValue
        let script = Self.script(name, action)
        Task {
            let result = await Task.detached { () -> String? in
                let process = Process(), pipe = Pipe()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                process.arguments = ["-e",script]
                process.standardOutput = pipe
                process.standardError = FileHandle.nullDevice
                do { try process.run() } catch { return nil }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
            }.value
            busy = false
            guard mediaID.isEmpty, source.rawValue == name else { return }
            guard let result else {
                message = "Check Automation permissions."
                return
            }
            let lines = result.components(separatedBy: "\n")
            playing = lines.first?.lowercased() == "playing"
            title = lines.count > 1 ? lines[1] : ""
            artist = lines.count > 2 ? lines[2] : ""
            message = title.isEmpty ? "Choose a track in \(name)" : ""
        }
    }
}

extension Player {
    func nextInZen() {
        guard !busy, !title.isEmpty else { return }
        let original = title
        let sourceID = mediaID
        busy = true
        message = ""
        Task {
            defer { busy = false }
            if nextSupported != false {
                _ = await Remote.send(["send","4"])
                if await changedVideo(original, sourceID) { return }
            }
            guard mediaID == sourceID, title == original else { return }
            guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier:sourceID).first?.processIdentifier else { return }
            nextStatus = await Task.detached { ZenNext.run(pid:pid,title:original) }.value
            if ["sent","shortcut"].contains(nextStatus), await changedVideo(original,sourceID) { return }
            guard mediaID == sourceID, title == original else { return }
            if nextStatus == "focus" { message = "Focus the YouTube player"; return }
            message = nextStatus == "no-tab" ? "Select the YouTube tab" : "Zen could not skip this video."
        }
    }

    private func changedVideo(_ original: String, _ sourceID: String) async -> Bool {
        for _ in 0..<25 {
            try? await Task.sleep(for:.milliseconds(100))
            if mediaID != sourceID || (!title.isEmpty && title != original) { return true }
        }
        return false
    }
}
