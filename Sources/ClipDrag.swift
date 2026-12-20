import SwiftUI

struct ClipLift: Equatable {
    let id: UUID
    let target: UUID?
}

extension StateModel {
    func reorder(_ id:UUID,to target:UUID) {
        guard id != target, let item = history.items.first(where:{$0.id == id}),
              let other = history.items.first(where:{$0.id == target}) else { return }
        guard item.pinned == other.pinned else {
            let hint = "Pinned cards stay first. Pin or unpin to change groups."
            notice = hint
            Task { [weak self] in
                try? await Task.sleep(for:.seconds(3))
                if self?.notice == hint { self?.notice = "" }
            }
            return
        }
        notice = ""
        withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .smooth(duration:0.23)) {
            _ = history.move(id,to:target)
        }
    }
}

struct MoveClipMenu: View {
    let model: StateModel
    let clip: Clip
    let vertical: Bool
    var body: some View {
        let group = model.history.items.filter { $0.pinned == clip.pinned }
        if group.count > 1, let index = group.firstIndex(where:{$0.id == clip.id}) {
            Divider()
            if index > 0 {
                Button(vertical ? "Move Up" : "Move Left") { model.reorder(clip.id,to:group[index-1].id) }
                if index > 1 { Button("Move to Front") { model.reorder(clip.id,to:group[0].id) } }
            }
            if index+1 < group.count {
                Button(vertical ? "Move Down" : "Move Right") { model.reorder(clip.id,to:group[index+1].id) }
            }
        }
    }
}

// Keep local reordering independent of pasteboard negotiation. Start a system
// drag only once the pointer leaves the panel.
struct ClipDrag: ViewModifier {
    @ObservedObject var model: StateModel
    let clip: Clip
    @Environment(\.accessibilityReduceMotion) var reduced
    @State private var translation: CGSize = .zero
    private var shift: CGSize {
        guard let lift = model.lift else { return .zero }
        if lift.id == clip.id { return translation }
        let cards = model.history.items
        guard let from = cards.firstIndex(where:{$0.id == lift.id}),
              let to = cards.firstIndex(where:{$0.id == lift.target}),
              let here = cards.firstIndex(where:{$0.id == clip.id}),
              cards[from].pinned == cards[to].pinned,
              (min(from,to)...max(from,to)).contains(here) else { return .zero }
        let direction:CGFloat = from < to ? -1 : 1
        return model.tab == 0 ? CGSize(width:146*direction,height:0) : CGSize(width:0,height:35*direction)
    }
    func body(content:Content) -> some View {
        let lifted = model.lift?.id == clip.id
        content
            .scaleEffect(lifted && !reduced ? 1.045 : 1)
            .shadow(color:.black.opacity(lifted ? 0.48 : 0),radius:lifted ? 9 : 0,y:4)
            .animation(reduced ? nil : .smooth(duration:0.15),value:lifted)
            .offset(shift)
            .animation(reduced || lifted || model.lift == nil ? nil : .snappy(duration:0.2),value:model.lift?.target)
            .overlay { Surface(model:model,clip:clip,translation:$translation).accessibilityHidden(true) }
    }

    struct Surface: NSViewRepresentable {
        let model: StateModel
        let clip: Clip
        @Binding var translation: CGSize
        func makeNSView(context:Context) -> Handle { Handle() }
        func updateNSView(_ view:Handle,context:Context) {
            view.model = model
            view.id = clip.id
            view.translate = { translation = $0 }
        }
    }

    final class Handle: NSView, NSDraggingSource {
        weak var model: StateModel?
        var id: UUID?
        private var origin: NSPoint?
        private var moving = false
        private var startCenter = NSPoint.zero
        var translate: (CGSize) -> Void = { _ in }
        private var startOffset: CGFloat = 0
        private var pointer = NSPoint.zero
        private var ticker: Timer?
        private var lastTick: TimeInterval = 0
        private var displacement: CGFloat {
            (enclosingScrollView?.contentView.bounds.minX ?? 0) - startOffset
        }

        private func velocity(_ scroll:NSScrollView) -> CGFloat {
            let p = scroll.convert(pointer,from:nil)
            let bounds = scroll.bounds
            guard bounds.contains(p), abs(pointer.y-startCenter.y) < 74 else { return 0 }
            let edge: CGFloat = 64
            let depth = max(0,1-min(p.x-bounds.minX,bounds.maxX-p.x)/edge)
            return (p.x < bounds.midX ? -1 : 1) * depth * (120 + 550 * depth)
        }
        private func stopScrolling() {
            ticker?.invalidate()
            ticker = nil
        }
        private func tick() {
            guard moving, model?.expanded == true, model?.tab == 0, let scroll = enclosingScrollView,
                  let document = scroll.documentView else { stopScrolling(); return }
            let now = ProcessInfo.processInfo.systemUptime
            let dt = min(now-lastTick,0.05)
            lastTick = now
            let clip = scroll.contentView
            let speed = velocity(scroll)
            let limit = max(0,document.frame.width-clip.bounds.width)
            let x = clip.bounds.minX
            guard speed != 0, speed > 0 ? x < limit : x > 0 else { stopScrolling(); return }
            remainder += speed * dt
            let step = remainder.rounded(.towardZero)
            guard step != 0 else { return }
            remainder -= step
            clip.scroll(to:NSPoint(x:min(limit,max(0,x+step)),y:clip.bounds.minY))
            scroll.reflectScrolledClipView(clip)
            updateLift()
        }
        private var remainder:CGFloat = 0
        func track(_ point:NSPoint) {
            moving = true
            pointer = point
            updateLift()
            guard model?.tab == 0, let scroll = enclosingScrollView, velocity(scroll) != 0 else {
                stopScrolling()
                return
            }
            guard ticker == nil else { return }
            lastTick = ProcessInfo.processInfo.systemUptime
            remainder = 0
            let timer = Timer(timeInterval:1.0/60,repeats:true) { [weak self] timer in
                guard let self else { timer.invalidate(); return }
                MainActor.assumeIsolated { self.tick() }
            }
            ticker = timer
            RunLoop.main.add(timer,forMode:.common)
        }
        private func updateLift() {
            guard let id, let origin, let model else { return }
            translate(CGSize(width:pointer.x-origin.x+displacement,height:origin.y-pointer.y))
            let lift = ClipLift(id:id,target:destination(pointer))
            if model.lift != lift { model.lift = lift }
        }
        override var isFlipped:Bool { true }
        override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
        override func hitTest(_ point:NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent, event.type != .rightMouseDown,
                  event.type != .rightMouseUp, !event.modifierFlags.contains(.control) else { return nil }
            let p = convert(point,from:superview)
            if bounds.height > 80 && p.x > bounds.maxX-32 && p.y > bounds.maxY-32 { return nil }
            return super.hitTest(point)
        }
        override func mouseDown(with event:NSEvent) {
            begin(at:event.locationInWindow)
        }
        func begin(at point:NSPoint) {
            reset()
            startOffset = enclosingScrollView?.contentView.bounds.minX ?? 0
            origin = point
            startCenter = convert(NSPoint(x:bounds.midX,y:bounds.midY),to:nil)
        }
        private func reset() {
            stopScrolling()
            if moving { model?.lift = nil; translate(.zero) }
            origin = nil
            moving = false
        }
        override func viewWillMove(toWindow newWindow:NSWindow?) {
            if newWindow == nil { reset() }
            super.viewWillMove(toWindow:newWindow)
        }
        // Use the original slots. The cards themselves slide while dragging.
        private func destination(_ point:NSPoint) -> UUID? {
            guard let model, let from = model.history.items.firstIndex(where:{$0.id == id}) else { return nil }
            let horizontal = model.tab == 0
            let dx = point.x - startCenter.x + displacement
            let dy = startCenter.y - point.y
            guard horizontal ? abs(dy) < 74 : abs(dx) < 96 else { return nil }
            let slot = from + Int((horizontal ? dx / 146 : dy / 35).rounded())
            let to = horizontal ? min(model.history.items.count-1,max(0,slot)) : slot
            guard to != from, model.history.items.indices.contains(to),
                  horizontal || to < 3 else { return nil }
            return model.history.items[to].id
        }
        override func mouseDragged(with event:NSEvent) {
            guard let origin, let root = window?.contentView else { return }
            let p = event.locationInWindow
            guard moving || hypot(p.x-origin.x,p.y-origin.y) >= 4 else { return }
            moving = true
            if !root.bounds.contains(root.convert(p,from:nil)) {
                reset()
                guard let clip = model?.history.items.first(where:{$0.id == id}) else { return }
                let writer:NSPasteboardWriting
                if let data = clip.png, let image = NSImage(data:data) { writer = image }
                else { writer = (clip.text ?? "") as NSString }
                let item = NSDraggingItem(pasteboardWriter:writer)
                let loc = convert(p,from:nil)
                item.setDraggingFrame(NSRect(x:loc.x-16,y:loc.y-16,width:32,height:32),
                    contents:NSImage(systemSymbolName:clip.png == nil ? "doc.on.clipboard" : "photo",accessibilityDescription:nil))
                beginDraggingSession(with:[item],event:event,source:self)
                return
            }
            track(p)
        }
        override func mouseUp(with event:NSEvent) {
            finish(at:event.locationInWindow)
        }
        func finish(at p:NSPoint) {
            defer { reset() }
            guard let origin, let model, let id else { return }
            if moving || hypot(p.x-origin.x,p.y-origin.y) >= 4 {
                if let other = destination(p) {
                    reset()
                    model.reorder(id,to:other)
                }
            } else if let clip = model.history.items.first(where:{$0.id == id}) { model.copy(clip) }
        }
        func draggingSession(_ session:NSDraggingSession,sourceOperationMaskFor context:NSDraggingContext) -> NSDragOperation { .copy }
    }
}
