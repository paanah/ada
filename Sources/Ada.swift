import CoreAudio
import SwiftUI
import Combine

@MainActor final class StateModel: ObservableObject {
    @Published var detectedPrompt: PromptNotice?
    @Published var hookNotice: PromptNotice?
    var prompt: PromptNotice? { hookNotice ?? detectedPrompt }
    var promptLoop: Task<Void,Never>?
    var noticeExpiry: Task<Void,Never>?
    @Published var watchPrompts = UserDefaults.standard.bool(forKey:"watchPromptButtons") {
        didSet {
            UserDefaults.standard.set(watchPrompts,forKey:"watchPromptButtons")
            observePrompts()
        }
    }
    @Published var requests: [Approval] = []
    var approval: Approval? { requests.first }
    var clients: [UUID:Int32] = [:]
    @Published var reviewing = false
    @Published var expanded = false
    @Published var inset: CGFloat = 32
    @Published var gap: CGFloat = 180
    @Published var pinned = false
    @Published var tab = 4
    @Published var minutes = 25
    private let disk = DispatchQueue(label:"az.panah.Ada.history",qos:.utility)
    private var store: ClipStore?
    private var loadingHistory = false
    private var liveHistory = false
    @Published var storageError = ""
    @Published var confirmClear = false
    @Published var history = History() {
        didSet {
            guard let store else { return }
            let snapshot = history
            disk.async { [weak self] in
                do { try store.save(snapshot) }
                catch { Task { @MainActor in self?.storageError = "Could not save clipboard history." } }
            }
        }
    }
    func startHistory() {
        liveHistory = true
        if enabled || FileManager.default.fileExists(atPath:FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Ada/Clipboard/index.ada").path) { loadHistory() }
    }
    private func loadHistory() {
        guard liveHistory, store == nil, !loadingHistory else { return }
        loadingHistory = true
        disk.async { [weak self] in
            do {
                let location = try ClipStore.local()
                let saved = try location.load()
                Task { @MainActor in
                    guard let self else { return }
                    self.loadingHistory = false
                    self.storageError = ""
                    self.history = saved ?? History()
                    self.store = location
                    if CommandLine.arguments.contains("--check-history") {
                        print("Restored \(self.history.items.count) cards, \(self.history.pins) pinned")
                    }
                    if self.enabled { self.startObserving(includeCurrent:saved == nil) }
                }
            } catch {
                Task { @MainActor in
                    self?.loadingHistory = false
                    self?.storageError = "History unavailable. Unlock Keychain and retry."
                }
            }
        }
    }
    func flushHistory() { disk.sync {} }
    func clearHistory(keepPins: Bool) {
        count = board.changeCount
        captureVersion &+= 1
        history.clear(keepPins:keepPins)
        confirmClear = false
        notice = ""
    }
    private var captureVersion = 0
    private func remember(_ item: Clip) {
        if !history.add(item) { notice = "Storage full. Unpin or delete a saved item." }
    }
    @Published var lift: ClipLift?
    @Published var copied: UUID?
    private var alarm: Timer?
    @Published var finished = false
    @Published var clock = Countdown() {
        didSet {
            alarm?.invalidate()
            finished = false
            guard let end = clock.end else { return }
            let timer = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in
                Task { @MainActor [weak self] in self?.checkEnd() }
            }
            alarm = timer
            RunLoop.main.add(timer, forMode: .common)
        }
    }
    func checkEnd() {
        guard let end = clock.end, end <= Date() else { return }
        clock = Countdown()
        finished = true
        NSSound.beep()
    }
    @Published var enabled = UserDefaults.standard.bool(forKey: "clipboard") {
        didSet {
            UserDefaults.standard.set(enabled, forKey: "clipboard")
            watch()
        }
    }
    var close: () -> Void = {}
    var open: () -> Void = {}
    private var watcher: Task<Void, Never>?
    @Published var notice = ""
    let meters = Meters()
    let player = Player()
    static let panelWidth: CGFloat = 500
    let bodyHeight: CGFloat = 198
    @Published var fullWidth = StateModel.panelWidth
    var compactWidth: CGFloat {
        if meters.flash != nil { return gap + 212 }
        if approval != nil || prompt != nil { return gap + 266 }
        if finished || clock.end != nil || clock.paused > 0 { return gap + (player.playing ? 200 : 148) }
        if player.playing { return gap + 98 }
        return max(86, gap + 12)
    }
    let board: NSPasteboard
    init(board: NSPasteboard = .general) { self.board = board }
    private var count = -1
    func watch() {
        watcher?.cancel()
        notice = ""
        guard enabled else { return }
        if liveHistory && store == nil { loadHistory(); return }
        startObserving()
    }
    func startObserving(includeCurrent: Bool = true) {
        count = includeCurrent ? -1 : board.changeCount
        watcher = Task {
            while !Task.isCancelled {
                if count != board.changeCount { await capture() }
                try? await Task.sleep(for: .milliseconds(280))
            }
        }
    }
    func refresh() {
        if store == nil && liveHistory { loadHistory() } else if enabled { count = -1 }
    }
    func capture() async {
        let version = captureVersion
        let current = board.changeCount
        count = current
        notice = ""
        if #available(macOS 15.4, *), board.accessBehavior == .alwaysDeny {
            notice = "Allow clipboard access for Ada in System Settings."
            return
        }
        guard let types = board.types, !types.isEmpty else {
            notice = "Clipboard empty or access denied."
            return
        }
        guard Clip.accepts(types) else {
            notice = "Skipped a private, temporary or file item."
            return
        }
        if let type = board.availableType(from: [.png, .tiff, .init("public.jpeg")]), let data = board.data(forType: type) {
            let clip = await Task.detached(priority: .utility) { Clip.picture(data) }.value
            guard !Task.isCancelled, count == current, version == captureVersion else { return }
            if let clip { remember(clip); return }
            notice = "Image too large or unreadable."
        }
        if let value = board.string(forType: .string), !value.isEmpty {
            guard value.utf8.count <= 500_000 else { notice = "Text exceeds 500 KB."; return }
            remember(Clip(text: value, png: nil, preview: nil))
        } else if notice.isEmpty {
            notice = "Check clipboard access and format."
        }
    }
    func copy(_ clip: Clip) {
        board.clearContents()
        let ok: Bool
        if let bytes = clip.png { ok = board.setData(bytes, forType: .png) }
        else { ok = board.setString(clip.text ?? "", forType: .string) }
        count = board.changeCount
        notice = ok ? "" : "Copy failed."
        if ok {
            copied = clip.id
            Task {
                try? await Task.sleep(for: .seconds(1))
                if copied == clip.id { copied = nil }
            }
        }
    }
}

final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { (NSApp.delegate as? Ada)?.collapse() }
}

final class IslandHost: NSHostingView<Island> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class Tracker: NSView {
    var hover: (Bool) -> Void = { _ in }
    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways,.mouseEnteredAndExited,.inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }
    override func mouseEntered(with event: NSEvent) { hover(true) }
    override func mouseExited(with event: NSEvent) { hover(false) }
}

#if !TESTING
@main
#endif
@MainActor final class Ada: NSObject, NSApplicationDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = Ada()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
    let model = StateModel()
    let panel = Panel(contentRect: .zero, styleMask: [.borderless,.nonactivatingPanel], backing: .buffered, defer: false)
    let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    var pending: Task<Void, Never>?
    var monitor: Any?
    var hoverEnabled: Bool { !UserDefaults.standard.bool(forKey: "clickOnly") }

    func applicationWillTerminate(_ notification: Notification) {
        for card in model.requests { model.finish(card,"pass") }
        model.flushHistory()
        model.player.stopping = true
        model.player.stream?.terminate()
        model.player.wave.select(nil)
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.level = .mainMenu + 2
        panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.stationary,.ignoresCycle]
        let tracker = Tracker(frame: .zero)
        let host = IslandHost(rootView: Island(model: model))
        host.sizingOptions = []
        host.wantsLayer = true
        host.layer?.mask = aperture
        aperture.backgroundColor = NSColor.black.cgColor
        aperture.anchorPoint = CGPoint(x: 0.5, y: 0)
        aperture.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        aperture.cornerCurve = .continuous
        tracker.wantsLayer = true
        tracker.addSubview(host)
        if !Profile.active && !CommandLine.arguments.contains("--check-ui") { tracker.hover = { [weak self] in self?.hover($0) } }
        panel.contentView = tracker
        model.close = { [weak self] in self?.collapse() }
        model.open = { [weak self] in
            guard let self else { return }
            self.showHome()
            self.model.reviewing = self.model.approval != nil
        }
        let check = CommandLine.arguments.contains("--check-ui")
        model.meters.start(live: !check && !Profile.active)
        Publishers.MergeMany([model.meters.objectWillChange.eraseToAnyPublisher(),
                              model.player.objectWillChange.eraseToAnyPublisher(),
                              model.objectWillChange.eraseToAnyPublisher()])
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateActivity() }.store(in: &observers)
        if !check && !Profile.active { model.startHistory(); model.player.start(); model.listenApprovals(); model.observePrompts() }
        status.button?.image = NSImage(systemSymbolName: "capsule.inset.filled", accessibilityDescription: "Ada") ?? NSImage(systemSymbolName: "capsule", accessibilityDescription: "Ada")
        let menu = NSMenu()
        menu.addItem(withTitle: "Home", action: #selector(showHome), keyEquivalent: "0")
        menu.addItem(withTitle: "Clipboard", action: #selector(showShelf), keyEquivalent: "1")
        menu.addItem(withTitle: "Timer", action: #selector(showTimer), keyEquivalent: "2")
        menu.addItem(withTitle: "Music", action: #selector(showMusic), keyEquivalent: "3")
        menu.addItem(withTitle: "Settings", action: #selector(showSettings), keyEquivalent: ",")
        menu.addItem(.separator())
        let item = menu.addItem(withTitle: "Open on hover", action: #selector(toggleHover), keyEquivalent: "")
        item.state = hoverEnabled ? .on : .off
        menu.addItem(withTitle: "Quit Ada", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        status.menu = menu
        NotificationCenter.default.addObserver(self, selector: #selector(layout), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(layout), name: NSWorkspace.didWakeNotification, object: nil)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53, self?.model.expanded == true { self?.collapse(); return nil }
            return event
        }
        layout()
        panel.orderFrontRegardless()
        if !check && CommandLine.arguments.contains("--enable-controls") {
            if !AXIsProcessTrusted() {
                requestControls()
            }
            report("controls active=\(model.meters.controlling) accessibility=\(AXIsProcessTrusted())")
        }
        if CommandLine.arguments.contains("--check-media") { Task { await checkMedia() } }
        if CommandLine.arguments.contains("--check-browser") { Task { await checkBrowser() } }
        if Profile.active { Task { await benchmark() } }
        if CommandLine.arguments.contains("--verify-live") && !check {
            Task { await verifyLive() }
        }
        if check {
            Task {
                try? await Task.sleep(for: .milliseconds(300))
                let small = panel.frame
                print("host",host.frame,host.isFlipped,host.layer?.isGeometryFlipped as Any,"mask",aperture.frame)
                if let bitmap = tracker.bitmapImageRepForCachingDisplay(in: tracker.bounds) {
                    tracker.cacheDisplay(in: tracker.bounds, to: bitmap)
                    try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: ".build/compact.png"))
                }
                precondition(Levels.step(1,up:true,fine:false) == 1 && Levels.step(0,up:false,fine:false) == 0)
                model.player.playing = true
                model.clock.start(60)
                try? await Task.sleep(for:.milliseconds(450))
                let dual = panel.frame
                precondition(dual.width > small.width)
                for kind in ["sound", "light"] {
                    model.meters.notify(kind)
                    try? await Task.sleep(for:.milliseconds(500))
                    precondition(panel.frame.width > dual.width)
                    if let bitmap = tracker.bitmapImageRepForCachingDisplay(in: tracker.bounds) {
                        tracker.cacheDisplay(in:tracker.bounds,to:bitmap)
                        try? bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:".build/\(kind).png"))
                    }
                }
                try? await Task.sleep(for:.milliseconds(1500))
                precondition(panel.frame == dual)
                model.player.playing = false
                model.clock = Countdown()
                try? await Task.sleep(for:.milliseconds(500))
                precondition(panel.frame == small)
                print("HUD checks passed",AXIsProcessTrusted(),Levels.setLight != nil)
                let demo = try! JSONDecoder().decode(Playback.self,from:Data(#"{"title":"Sample video","artist":"Ada","bundleIdentifier":"com.apple.QuickTimePlayerX","playing":true,"elapsedTimeMicros":65000000,"durationMicros":240000000}"#.utf8))
                let playback = Player()
                playback.receive(demo,nil)
                precondition(!playback.visualize && playback.wave.source == nil)
                playback.visualize = true
                playback.playing = false
                precondition(!playback.visualize && playback.wave.source == nil)
                playback.playing = true
                playback.visualize = true
                playback.title = "Another track"
                precondition(!playback.visualize && playback.wave.source == nil)
                precondition(PromptNotice.classify(["skip","send"],source:.codex)?.question == true)
                precondition(PromptNotice.classify(["allow","deny"],source:.claude)?.question == false)
                precondition(PromptNotice.classify(["send"],source:.codex) == nil)
                print("Prompt detection, waveform opt-in, pause, track change passed")
                let signal = Amplitudes()
                var values = [Float](repeating:0.0,count:100)
                values[50] = 0.5
                values.withUnsafeMutableBytes { data in
                    var list = AudioBufferList(mNumberBuffers:1,mBuffers:AudioBuffer(mNumberChannels:1,mDataByteSize:UInt32(data.count),mData:data.baseAddress))
                    signal.receive(&list)
                }
                precondition(signal.read()[2] > 0.5)
                try? await Task.sleep(for:.milliseconds(150))
                for _ in 0..<22 { _ = signal.read() }
                precondition(signal.read().allSatisfy { $0 < 0.01 })
                let sparse = try! JSONDecoder().decode(Playback.self,from:Data(#"{"title":"Sample video","bundleIdentifier":"com.apple.QuickTimePlayerX","playing":false}"#.utf8))
                let other = try! JSONDecoder().decode(Playback.self,from:Data(#"{"title":"New video","bundleIdentifier":"com.apple.QuickTimePlayerX","playing":true}"#.utf8))
                model.player.receive(demo,nil)
                model.player.receive(sparse,nil)
                precondition(model.player.seekable && model.player.position() >= 65 && model.player.duration == 240)
                model.player.receive(other,nil)
                precondition(!model.player.seekable && model.player.duration == 0)
                model.player.receive(demo,nil)
                precondition(model.player.seekable && model.player.position() >= 65)
                try? await Task.sleep(for:.milliseconds(450))
                if let bitmap = tracker.bitmapImageRepForCachingDisplay(in: tracker.bounds) {
                    tracker.cacheDisplay(in:tracker.bounds,to:bitmap)
                    try? bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:".build/media.png"))
                }
                for example in ["Ada", "Ocean blue", "https://developer.apple.com", "Meet at 10 tomorrow"] {
                    model.history.add(Clip(text: example, png: nil, preview: nil))
                }
                for command in [Player.Command.refresh, .next, .previous, .toggle] {
                    let script = NSAppleScript(source: Player.script("Music", command.rawValue))!
                    var error: NSDictionary?
                    precondition(script.compileAndReturnError(&error), String(describing: error))
                }
                model.history.togglePin(model.history.items[0].id)
                let mediaFrame = panel.frame
                for _ in 0..<100 { expand(); collapse() }
                for _ in 0..<30 where panel.frame != mediaFrame { try? await Task.sleep(for: .milliseconds(100)) }
                precondition(panel.frame == mediaFrame, "expected \(small) got \(panel.frame)")
                precondition(model.tab == 4)
                for tab in [4,0,3,1,2] {
                    show(tab)
                    try? await Task.sleep(for: .milliseconds(550))
                    precondition(panel.frame.width <= 500 && panel.frame.height == model.inset + 198)
                    precondition(panel.isVisible && host.bounds.size == panel.frame.size && panel.frame.height > small.height)
                    if let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                        host.cacheDisplay(in: host.bounds, to: bitmap)
                        try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: ".build/tab\(tab).png"))
                    }
                }
                showShelf()
                try? await Task.sleep(for:.milliseconds(300))
                let original = model.history.items
                model.reorder(original[1].id,to:original[3].id)
                precondition(model.history.items.last?.id == original[1].id)
                precondition(model.history.items.first?.id == original[0].id)
                try? await Task.sleep(for:.milliseconds(350))
                print("Clipboard order checks passed")
                @MainActor func anchor(_ node:NSView) -> ShelfWheel.Anchor? {
                    if let wheel = node as? ShelfWheel.Anchor { return wheel }
                    for child in node.subviews { if let wheel = anchor(child) { return wheel } }
                    return nil
                }
                guard let wheel = anchor(host), let clip = wheel.enclosingScrollView?.contentView else {
                    fatalError("Missing shelf wheel")
                }
                precondition(wheel.move(by:48) && clip.bounds.minX > 0)
                try? await Task.sleep(for:.milliseconds(150))
                precondition(clip.bounds.minX > 0 && wheel.move(by:-500) && clip.bounds.minX == 0)
                print("Clipboard wheel checks passed")
                @MainActor func handle(_ node:NSView,_ id:UUID) -> ClipDrag.Handle? {
                    if let view = node as? ClipDrag.Handle, view.id == id { return view }
                    for child in node.subviews { if let found = handle(child,id) { return found } }
                    return nil
                }
                let saved = model.history
                for i in 0..<7 { model.history.add(Clip(text:"S-\(i)",png:nil,preview:nil)) }
                try? await Task.sleep(for:.milliseconds(350))
                let order = model.history.items.map(\.id)
                let dragged = order[1]
                guard let first = handle(host,dragged), let scroll = first.enclosingScrollView,
                      scroll === wheel.enclosingScrollView else { fatalError("Missing drag scroll view") }
                let start = first.convert(NSPoint(x:first.bounds.midX,y:first.bounds.midY),to:nil)
                let frame = scroll.convert(scroll.bounds,to:nil)
                let right = NSPoint(x:frame.maxX-2,y:start.y)
                let middle = NSPoint(x:frame.midX,y:start.y)
                let left = NSPoint(x:frame.minX+2,y:start.y)
                first.begin(at:start)
                first.track(right)
                for _ in 0..<45 where clip.bounds.minX < 600 { try? await Task.sleep(for:.milliseconds(50)) }
                precondition(clip.bounds.minX >= 600 && model.lift?.id == dragged,"Right edge did not scroll")
                first.track(middle)
                let stopped = clip.bounds.minX
                try? await Task.sleep(for:.milliseconds(120))
                precondition(clip.bounds.minX == stopped)
                first.track(right)
                for _ in 0..<45 where model.lift?.target != order.last { try? await Task.sleep(for:.milliseconds(50)) }
                first.finish(at:right)
                precondition(model.history.items.last?.id == dragged && model.lift == nil,"Wrong right drop")
                try? await Task.sleep(for:.milliseconds(350))
                let afterDrop = clip.bounds.minX
                try? await Task.sleep(for:.milliseconds(120))
                precondition(clip.bounds.minX == afterDrop && afterDrop > 0)
                let last = handle(host,dragged)!
                last.begin(at:last.convert(NSPoint(x:last.bounds.midX,y:last.bounds.midY),to:nil))
                last.track(left)
                for _ in 0..<65 where clip.bounds.minX > 0 { try? await Task.sleep(for:.milliseconds(50)) }
                precondition(clip.bounds.minX == 0,"Left edge did not scroll")
                last.track(start)
                last.finish(at:start)
                precondition(model.history.items.map(\.id) == order && model.lift == nil,"Wrong left drop")
                model.history = saved
                print("Edge drag, stop, release and reverse checks passed")
                model.confirmClear = true
                try? await Task.sleep(for:.milliseconds(300))
                if let bitmap = host.bitmapImageRepForCachingDisplay(in:host.bounds) {
                    host.cacheDisplay(in:host.bounds,to:bitmap)
                    try? bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:".build/tabClear.png"))
                }
                precondition(model.history.items.count == 4)
                model.clearHistory(keepPins:true)
                precondition(model.history.items.count == 1 && model.history.pins == 1)
                model.clearHistory(keepPins:false)
                precondition(model.history.items.isEmpty)
                collapse()
                try? await Task.sleep(for: .milliseconds(450))
                expand()
                precondition(model.tab == 4)
                model.close()
                model.open()
                precondition(model.tab == 4)
                for choice in ["allow","session"] {
                    var pair = [Int32](repeating:-1,count:2)
                    precondition(socketpair(AF_UNIX,SOCK_STREAM,0,&pair) == 0)
                    let sample = Approval(source:choice == "allow" ? "Codex" : "Claude",tool:"Bash",detail:"pwd",test:true)
                    model.requests.append(sample)
                    model.clients[sample.id] = pair[0]
                    if model.expanded { collapse() }
                    expand()
                    precondition(model.reviewing)
                    model.keepReviewOpen()
                    precondition(model.pinned && model.reviewing)
                    try? await Task.sleep(for:.milliseconds(400))
                    precondition(model.reviewing && model.expanded)
                    model.finish(sample,choice)
                    precondition(ApprovalChannel.line(pair[1],seconds:1,limit:128) == Data(choice.utf8))
                    Darwin.close(pair[1])
                    try? await Task.sleep(for:.milliseconds(450))
                    precondition(!model.expanded && !model.pinned && panel.frame == mediaFrame)
                }
                print("Approval collapse checks passed")
                model.choose(120)
                precondition(model.minutes == 99)
                model.choose(25)
                model.toggleTimer()
                model.clock.start(965)
                model.toggleTimer()
                precondition(model.clock.paused == 965)
                model.toggleTimer()
                precondition(model.running && model.clock.remaining() == 965)
                showTimer()
                try? await Task.sleep(for: .milliseconds(600))
                if let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                    host.cacheDisplay(in:host.bounds,to:bitmap)
                    try? bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:".build/tabRunning.png"))
                }
                print("Overview and timer checks passed")
                print("UI checks passed",model.meters.light as Any,model.meters.sound as Any)
                NSApp.terminate(nil)
            }
        }
    }
    @objc func toggleHover(_ sender: NSMenuItem) {
        UserDefaults.standard.set(hoverEnabled, forKey: "clickOnly")
        sender.state = hoverEnabled ? .on : .off
    }
    @objc func showHome() { show(4) }
    @objc func showMusic() { show(3) }
    @objc func showShelf() { show(0) }
    @objc func showTimer() { show(1) }
    @objc func showSettings() { show(2) }
    func show(_ tab: Int) {
        model.tab = tab
        model.reviewing = false
        model.pinned = true
        transition(true)
        panel.makeKeyAndOrderFront(nil)
    }
    func hover(_ inside: Bool) {
        pending?.cancel()
        guard !model.pinned, inside ? hoverEnabled && !model.expanded : model.expanded else { return }
        pending = Task {
            try? await Task.sleep(for: .milliseconds(inside ? 65 : 175))
            guard !Task.isCancelled, !model.pinned, panel.frame.contains(NSEvent.mouseLocation) == inside else { return }
            if inside { expand() } else { collapse() }
        }
    }
    private var observers = Set<AnyCancellable>()
    private func updateActivity() {
        guard !model.expanded, aperture.bounds.width != model.compactWidth else { return }
        transition(false, activity: true)
    }
    let aperture = CALayer()
    private var motionID = 0
    func expand() {
        guard !model.expanded else { return }
        model.tab = 4
        model.reviewing = model.approval != nil
        transition(true)
    }
    func collapse() {
        model.reviewing = false
        model.confirmClear = false
        model.pinned = false
        if panel.isKeyWindow { panel.resignKey() }
        transition(false)
    }
    private func transition(_ open: Bool, activity: Bool = false) {
        if !activity { pending?.cancel() }
        guard activity || model.expanded != open else { return }
        motionID += 1
        let generation = motionID
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let duration = open ? 0.35 : 0.30
        if open { resize(true) } else if activity && panel.frame.width < model.compactWidth { resize(false) }
        let previous = aperture.presentation() ?? aperture
        let bounds = previous.bounds
        let radius = previous.cornerRadius
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in
            Task { @MainActor in
                guard let self, self.motionID == generation, !self.model.expanded else { return }
                self.resize(false)
            }
        }
        setAperture(open)
        if !reduced {
            for (key, from, to) in [("bounds", NSValue(rect: bounds), NSValue(rect: aperture.bounds)),
                                     ("cornerRadius", NSNumber(value: Double(radius)), NSNumber(value: Double(aperture.cornerRadius)))] {
                let animation = CABasicAnimation(keyPath: key)
                animation.fromValue = from
                animation.toValue = to
                animation.duration = duration
                animation.timingFunction = open ? CAMediaTimingFunction(controlPoints: 0.19, 0.88, 0.28, 1) : CAMediaTimingFunction(controlPoints: 0.26, 0.15, 0.22, 1)
                aperture.add(animation, forKey: key)
            }
        }
        CATransaction.commit()
        if activity { return }
        withAnimation(reduced ? nil : .easeOut(duration: open ? 0.19 : 0.12).delay(open ? 0.055 : 0)) {
            model.expanded = open
        }
    }
    private func setAperture(_ full: Bool) {
        aperture.position = CGPoint(x: model.fullWidth/2, y: 0)
        aperture.bounds = CGRect(x: 0, y: 0, width: full ? model.fullWidth : model.compactWidth,
                                 height: model.inset + (full ? model.bodyHeight : 0))
        aperture.cornerRadius = full ? 26 : 15
    }
    @objc func layout() {
        model.checkEnd()
        motionID += 1
        resize(model.expanded)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        aperture.removeAllAnimations()
        setAperture(model.expanded)
        CATransaction.commit()
    }
    func resize(_ full: Bool) {
        let internalScreen = NSScreen.screens.first { screen in
            guard let id = screen.deviceDescription[.init("NSScreenNumber")] as? UInt32 else { return false }
            return CGDisplayIsBuiltin(id) != 0
        }
        model.meters.display = internalScreen?.deviceDescription[.init("NSScreenNumber")] as? UInt32
        guard let screen = internalScreen ?? NSScreen.screens.first else { return }
        let inset = max(25, screen.safeAreaInsets.top)
        let gap: CGFloat
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            gap = max(0, right.minX - left.maxX)
        } else { gap = 24 }
        let available = min(screen.frame.width - 8, StateModel.panelWidth)
        if model.fullWidth != available { model.fullWidth = available }
        if model.inset != inset { model.inset = inset }
        if model.gap != gap { model.gap = gap }
        let width = full ? available : model.compactWidth
        let height = inset + (full ? model.bodyHeight : 0)
        let frame = NSRect(x: floor(screen.frame.midX - width/2), y: screen.frame.maxY-height, width: width, height: height)
        // Keep the content at its final size and screen coordinates throughout the reveal.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if panel.frame != frame { panel.setFrame(frame, display: false) }
        let canvas = NSRect(x: floor(screen.frame.midX - available/2) - frame.minX,
                            y: height - inset - model.bodyHeight, width: available, height: inset + model.bodyHeight)
        if let host = panel.contentView?.subviews.first, host.frame != canvas { host.frame = canvas }
        CATransaction.commit()
    }
}
