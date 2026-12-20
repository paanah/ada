import AppKit

enum ZenNext {
    static func string(_ element: AXUIElement, _ key: String) -> String {
        ZenCover.value(element,key) as? String ?? ""
    }

    static func find(_ root: AXUIElement, web: Bool = false, limit: Int = 300,
                     _ match: (AXUIElement,String) -> Bool) -> AXUIElement? {
        var nodes = [root]
        var index = 0
        while index < min(limit,nodes.count) {
            let node = nodes[index]
            index += 1
            let role = string(node,"AXRole")
            if match(node,role) { return node }
            if role == "AXMenu" || (!web && role == "AXWebArea") { continue }
            if let children = ZenCover.value(node,"AXChildren") as? [AXUIElement] {
                nodes.append(contentsOf:children.prefix(100))
            }
        }
        return nil
    }

    static func video(_ window: AXUIElement, title: String) -> AXUIElement? {
        guard !title.isEmpty, VideoID.matches(title,string(window,"AXTitle")) else { return nil }
        return find(window) { node,role in
            guard role == "AXWebArea" else { return false }
            let value = ZenCover.value(node,"AXURL")
            guard let url = (value as? URL)?.absoluteString ?? (value as? String) else { return false }
            return VideoID.parse(url) != nil
        }
    }

    static func run(pid: pid_t, title: String) -> String {
        guard AXIsProcessTrusted() else { return "access" }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.25)
        guard let windows = ZenCover.value(app,"AXWindows") as? [AXUIElement] else { return "windows" }
        for window in windows.prefix(10) {
            if let area = video(window,title:title) {
                if pressNext(area) { return "sent" }
                return shortcut(app:app, area:area, pid:pid)
            }
        }
        return "no-tab"
    }

    // Never send a printable key to a search field, comment or different tab.
    static func shortcut(app: AXUIElement, area: AXUIElement, pid: pid_t) -> String {
        guard let focus = ZenCover.value(app,"AXFocusedUIElement"),
              CFGetTypeID(focus) == AXUIElementGetTypeID() else { return "focus" }
        let node = focus as! AXUIElement
        guard ["AXGroup","AXButton","AXSlider","AXLink"].contains(string(node,"AXRole")) else { return "focus" }
        var current = node
        var player = false
        for _ in 0..<14 {
            if CFEqual(current,area) { break }
            if string(current,"AXIdentifier") == "movie_player" ||
                [string(current,"AXTitle"),string(current,"AXDescription")].contains("YouTube Video Player") {
                player = true
            }
            guard let parent = ZenCover.value(current,"AXParent"),
                  CFGetTypeID(parent) == AXUIElementGetTypeID() else { return "focus" }
            current = parent as! AXUIElement
        }
        guard player, CFEqual(current,area),
              let check = ZenCover.value(app,"AXFocusedUIElement"), CFEqual(check,node),
              let down = CGEvent(keyboardEventSource:nil,virtualKey:45,keyDown:true),
              let up = CGEvent(keyboardEventSource:nil,virtualKey:45,keyDown:false) else { return "focus" }
        for event in [down,up] {
            event.flags = .maskShift
            event.postToPid(pid)
        }
        return "shortcut"
    }

    static func nextControl(_ area: AXUIElement) -> AXUIElement? {
        find(area,web:true,limit:220) { node,role in
            guard role == "AXButton" || role == "AXLink" else { return false }
            let name = [string(node,"AXDescription"),string(node,"AXTitle")]
            return name.contains { label in
                label.lowercased().replacingOccurrences(of:" ",with:"").hasSuffix("(shift+n)")
            }
        }
    }

    static func pressNext(_ area: AXUIElement) -> Bool {
        guard let next = nextControl(area) else { return false }
        return AXUIElementPerformAction(next,kAXPressAction as CFString) == .success
    }
}
