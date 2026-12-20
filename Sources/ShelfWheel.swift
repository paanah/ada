import SwiftUI

// Mounted inside the shelf so only its own scroll view receives wheel events.
struct ShelfWheel: NSViewRepresentable {
    func makeNSView(context: Context) -> Anchor { Anchor() }
    func updateNSView(_ view: Anchor, context: Context) {}

    final class Anchor: NSView {
        private var monitor: Any?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, let window = self.window, event.window === window,
                      let scroll = self.enclosingScrollView, !self.isHiddenOrHasHiddenAncestor,
                      scroll.bounds.contains(scroll.convert(event.locationInWindow, from:nil)),
                      abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX),
                      event.modifierFlags.intersection([.command,.option,.control]).isEmpty else { return event }
                let distance = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 48
                return self.move(by:-distance) ? nil : event
            }
        }

        func move(by distance: CGFloat) -> Bool {
            guard let scroll = enclosingScrollView, let document = scroll.documentView else { return false }
            let clip = scroll.contentView
            let maxX = document.frame.width - clip.bounds.width
            guard maxX > 0 else { return false }
            var point = clip.bounds.origin
            point.x = min(maxX,max(0,point.x + distance))
            clip.scroll(to: point)
            scroll.reflectScrolledClipView(clip)
            return true
        }
    }
}
