import AppKit
import ImageIO

enum ZenCover {
    static func value(_ item: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var out: CFTypeRef?
        guard AXUIElementCopyAttributeValue(item,attribute as CFString,&out) == .success else { return nil }
        return out
    }
    static func locate(pid: pid_t, title: String) -> (String?,String) {
        guard AXIsProcessTrusted() else { return (nil,"access") }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.25)
        guard let windows = value(app,"AXWindows") as? [AXUIElement] else { return (nil,"windows") }
        var result = "no-match"
        for window in windows.prefix(10) {
            let caption = value(window,"AXTitle") as? String ?? ""
            guard caption.localizedCaseInsensitiveContains("youtube") else { continue }
            guard VideoID.matches(title,caption) else { result = "different-title"; continue }
            result = "no-url"
            var nodes = [window]
            var index = 0
            while index < min(nodes.count,550) {
                if Task.isCancelled { return (nil,"cancelled") }
                let element = nodes[index]
                index += 1
                let role = value(element,"AXRole") as? String ?? ""
                if role == "AXWindow" || role == "AXWebArea" {
                    for attr in ["AXDocument","AXURL"] {
                        let v = value(element,attr)
                        if let raw = (v as? URL)?.absoluteString ?? (v as? String), let id = VideoID.parse(raw) { return (id,"document") }
                    }
                }
                if role == "AXWebArea" { continue }
                if role == "AXTextField" || role == "AXComboBox" {
                    let ident = value(element,"AXIdentifier") as? String ?? ""
                    let sub = value(element,"AXSubrole") as? String ?? ""
                    if sub != "AXSecureTextField", (ident.contains("urlbar") || sub == "AXURLField" || (ident.isEmpty && role == "AXComboBox")),
                       let v = value(element,"AXValue") as? String, let id = VideoID.parse(v) { return (id,"address") }
                }
                if let children = value(element,"AXChildren") as? [AXUIElement] { nodes.append(contentsOf:children.prefix(100)) }
            }
        }
        return (nil,result)
    }
    static func download(_ key: String) async -> CGImage? {
        guard let url = URL(string:"https://i.ytimg.com/vi/"+key+"/mqdefault.jpg") else { return nil }
        let session = URLSession(configuration:.ephemeral)
        defer { session.finishTasksAndInvalidate() }
        guard let (bytes,response) = try? await session.data(for:URLRequest(url:url,timeoutInterval:6)),
              (response as? HTTPURLResponse)?.statusCode == 200, bytes.count < 2_000_000,
              let source = CGImageSourceCreateWithData(bytes as CFData,nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source,0,nil)
    }
}

extension Player {
    func updateZenCover() {
        guard mediaID == "app.zen-browser.zen", artwork == nil, playing, live,
              let pid = NSRunningApplication.runningApplications(withBundleIdentifier:mediaID).first?.processIdentifier else {
            coverJob?.cancel()
            coverJob = nil
            return
        }
        guard coverJob == nil else { return }
        let expected = title
        coverJob = Task { [weak self] in
            var key: String?
            while !Task.isCancelled {
                guard let self, self.title == expected, self.artwork == nil else { return }
                if key == nil {
                    let found = await Task.detached(priority:.utility) { ZenCover.locate(pid:pid,title:expected) }.value
                    guard !Task.isCancelled else { return }
                    self.coverStatus = found.1
                    key = found.0
                }
                if let key {
                    if let image = await ZenCover.download(key), !Task.isCancelled, self.title == expected, self.artwork == nil {
                        self.artwork = NSImage(cgImage:image,size:.zero)
                        self.coverStatus = "thumbnail"
                        return
                    }
                    self.coverStatus = "download"
                }
                try? await Task.sleep(for:.seconds(key == nil ? 3 : 20))
            }
        }
    }
}
