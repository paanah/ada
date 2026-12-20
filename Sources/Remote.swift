import AppKit
import ImageIO

struct Playback: Decodable, Sendable {
    struct Capability: Decodable, Sendable {
        let id: Int?
        let enabled: Bool?
    }
    let supportedCommands: [Capability]?
    let processIdentifier: Int32?
    let title, artist, bundleIdentifier, parentApplicationBundleIdentifier: String?
    let durationMicros, elapsedTimeMicros, timestampEpochMicros, playbackRate: Double?
    let playing, prohibitsSkip: Bool?
    let artworkData: Data?
    var id: String { parentApplicationBundleIdentifier ?? bundleIdentifier ?? "" }
    var duration: Double { (durationMicros ?? 0)/1e6 }
    var rate: Double { playing == true ? max(0, playbackRate ?? 1) : 0 }
    var position: Double {
        let age = timestampEpochMicros.map { Date().timeIntervalSince1970-$0/1e6 } ?? 0
        return max(0, (elapsedTimeMicros ?? 0)/1e6 + max(0,age)*rate)
    }
    func cover() -> CGImage? {
        guard let artworkData, let src = CGImageSourceCreateWithData(artworkData as CFData,nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(src,0,[
            kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceCreateThumbnailWithTransform:true,
            kCGImageSourceThumbnailMaxPixelSize:360
        ] as CFDictionary)
    }
}

enum Remote {
    struct Update: Decodable { let payload: Playback }
    static func process(_ args: [String]) -> Process {
        let p = Process()
        let base = Bundle.main.bundleURL.appendingPathComponent("Contents")
        p.executableURL = URL(fileURLWithPath:"/usr/bin/perl")
        p.arguments = [base.appendingPathComponent("Resources/mediaremote-adapter.pl").path,
                       base.appendingPathComponent("Frameworks/MediaRemoteAdapter.framework").path] + args
        p.standardError = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        return p
    }
    static func send(_ args: [String]) async -> Bool {
        await Task.detached {
            let p = process(args)
            do { try p.run() } catch { return false }
            p.waitUntilExit()
            return p.terminationStatus == 0
        }.value
    }
}

extension Player {
    func refreshRemote() {
        let revision = mediaRevision
        Task {
            let state = await Task.detached { () -> Playback? in
                let p = Remote.process(["get","--micros","--allow-missing-title"])
                let pipe = Pipe()
                p.standardOutput = pipe
                do { try p.run() } catch { return nil }
                return try? JSONDecoder().decode(Playback.self,from:pipe.fileHandleForReading.readDataToEndOfFile())
            }.value
            if revision == mediaRevision, let state, state.id == mediaID { receive(state,state.cover()) }
        }
    }
    func listen() {
        let process = Remote.process(["stream","--micros","--no-diff","--allow-missing-title"])
        let pipe = Pipe()
        process.standardOutput = pipe
        do { try process.run() } catch { return }
        stream = process
        Task.detached(priority:.userInitiated) { [weak self] in
            var pending = Data()
            let handle = pipe.fileHandleForReading
            while true {
                let bytes = handle.availableData
                if bytes.isEmpty { break }
                pending.append(bytes)
                while let end = pending.firstIndex(of:10) {
                    let row = pending[..<end]
                    pending.removeSubrange(...end)
                    guard let state = try? JSONDecoder().decode(Remote.Update.self,from:row).payload else { continue }
                    let cover = state.cover()
                    await self?.receive(state,cover)
                }
            }
            await self?.lostStream()
        }
    }
    func lostStream() {
        stream = nil
        guard !stopping else { return }
        reset()
        Task {
            try? await Task.sleep(for:.seconds(5))
            if !stopping { listen() }
        }
    }
    func receive(_ state: Playback, _ image: CGImage?) {
        guard !state.id.isEmpty else { if !mediaID.isEmpty { reset() }; return }

        mediaRevision &+= 1
        let changed = mediaID != state.id || title != (state.title ?? "") ||
            (state.artist.map { !artist.isEmpty && !$0.isEmpty && artist != $0 } ?? false)
        let now = Date()
        let previous = changed ? 0 : max(0, anchor + now.timeIntervalSince(stamp)*speed)
        if changed {
            hasElapsed = false
            skipBlocked = false
        }
        if (changed || mediaPID != state.processIdentifier) && visualize { visualize = false }
        if changed { nextSupported = nil }
        if let next = state.supportedCommands?.first(where: { $0.id == 4 }) {
            nextSupported = next.enabled
        }
        mediaID = state.id
        mediaPID = state.processIdentifier
        if changed {
            coverJob?.cancel()
            coverJob = nil
            coverStatus = "none"
            artwork = nil
            sourceIcon = NSWorkspace.shared.urlForApplication(withBundleIdentifier:state.id).map { NSWorkspace.shared.icon(forFile:$0.path) }
            appName = NSWorkspace.shared.urlForApplication(withBundleIdentifier:state.id)?.deletingPathExtension().lastPathComponent ?? "Media"
        }
        if let image { artwork = NSImage(cgImage:image,size:.zero) }
        title = state.title ?? ""
        artist = state.artist ?? (changed ? "" : artist)
        // Zen sometimes sends only title and play state between full updates.
        if changed || state.duration > 0 { duration = state.duration }
        if let blocked = state.prohibitsSkip { skipBlocked = blocked }
        if state.elapsedTimeMicros != nil { hasElapsed = true }
        seekable = duration > 0 && duration < 1e7 && !skipBlocked && hasElapsed
        anchor = state.elapsedTimeMicros == nil ? previous : state.position
        stamp = now
        speed = state.rate
        playing = state.playing == true
        updateZenCover()
        message = ""
    }
    func position(_ date: Date = Date()) -> Double {
        min(duration,max(0,anchor + date.timeIntervalSince(stamp)*speed))
    }
    func seek(_ value: Double) {
        guard seekable, value.isFinite else { return }
        let target = min(duration,max(0,value))
        mediaRevision &+= 1
        anchor = target
        stamp = Date()
        if mediaID.isEmpty {
            scriptAction("set player position to " + String(target))
        } else {
            Task {
                if !(await Remote.send(["seek",String(Int(target*1e6))])) { message = "Could not seek" }
                try? await Task.sleep(for:.milliseconds(450))
                refreshRemote()
            }
        }
    }
}
