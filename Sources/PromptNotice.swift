import AppKit

struct PromptNotice: Equatable, Sendable {
    enum Source: String, Sendable {
        case codex = "Codex", claude = "Claude"
        var bundle: String {
            self == .codex ? "com.openai.codex" : "com.anthropic.claudefordesktop"
        }
    }
    let source: Source
    let question: Bool

    static func classify(_ labels: Set<String>, source: Source) -> PromptNotice? {
        let choices = !labels.isDisjoint(with:["skip","skip question","skip all","skip for now"])
        let send = !labels.isDisjoint(with:["send","submit","submit answers","next","continue","answer","send answers"])
        if choices && send { return Self(source:source,question:true) }
        let allow = !labels.isDisjoint(with:["allow","approve","allow once","yes, proceed","yes, allow","yes","approve once","allow for this session","always allow"])
        let deny = !labels.isDisjoint(with:["deny","no","reject","decline","don't allow","don’t allow","no, tell codex what to do differently"])
        return allow && deny ? Self(source:source,question:false) : nil
    }

    // Only match button names. Do not read messages, answers or input field values.
    static func detect(pid:pid_t,source:Source,diagnostic:Bool = false) -> PromptNotice? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.15)
        var roots = Array((ZenCover.value(app,"AXWindows") as? [AXUIElement] ?? []).prefix(2))
        if let focused = ZenCover.value(app,"AXFocusedWindow"),
           CFGetTypeID(focused) == AXUIElementGetTypeID() {
            let window = focused as! AXUIElement
            roots.removeAll { CFEqual($0,window) }
            roots.insert(window,at:0)
        }
        for root in roots {
            var nodes = [root]
            var buttons: [AXUIElement] = []
            var index = 0
            while index < min(64,nodes.count) {
                let node = nodes[index]
                index += 1
                let role = ZenCover.value(node,"AXRole") as? String ?? ""
                if role == "AXWebArea" {
                    let predicate: [String:Any] = ["AXSearchKey":"AXButtonSearchKey","AXDirection":"AXDirectionNext","AXResultsLimit":1200]
                    var result: CFTypeRef?
                    if AXUIElementCopyParameterizedAttributeValue(node,"AXUIElementsForSearchPredicate" as CFString,predicate as CFDictionary,&result) == .success,
                       let items = result as? [AXUIElement], !items.isEmpty {
                        buttons.append(contentsOf:items.suffix(55))
                        continue
                    }
                }
                if role == "AXButton" { buttons.append(node); continue }
                if ["AXWindow","AXSheet","AXGroup","AXScrollArea","AXWebArea","AXSplitGroup"].contains(role),
                   let children = ZenCover.value(node,"AXChildren") as? [AXUIElement] {
                    nodes.append(contentsOf:children.suffix(12).reversed())
                }
            }
            var names = Set<String>()
            for button in buttons {
                var values: CFArray?
                guard AXUIElementCopyMultipleAttributeValues(button,["AXTitle","AXDescription","AXHelp"] as CFArray,[],&values) == .success else { continue }
                for case let name as String in values as? [Any] ?? [] where !name.isEmpty && name.count < 70 {
                    let label = name.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
                    names.insert(label.components(separatedBy:" (").first ?? label)
                }
            }
            if diagnostic { print(source.rawValue,buttons.count,names.intersection(["skip","send","submit","approve","allow","deny","cancel","skip question","next","continue"])) }
            if let notice = classify(names,source:source) { return notice }
        }
        return nil
    }
}

extension StateModel {
    func observePrompts() {
        promptLoop?.cancel()
        detectedPrompt = nil
        guard watchPrompts else { return }
        promptLoop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                var found: PromptNotice?
                if self.approval == nil && AXIsProcessTrusted() {
                    for source in [PromptNotice.Source.codex,.claude] {
                        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier:source.bundle).first?.processIdentifier else { continue }
                        found = await Task.detached(priority:.utility) { PromptNotice.detect(pid:pid,source:source) }.value
                        if found != nil { break }
                    }
                }
                guard !Task.isCancelled else { return }
                if self.detectedPrompt != found { self.detectedPrompt = found }
                try? await Task.sleep(for:.seconds(2))
            }
        }
    }

    func receivedNotice(_ card: Approval) {
        guard card.source == "Claude", !requests.contains(where: { $0.source == "Claude" }) else { return }
        noticeExpiry?.cancel()
        hookNotice = PromptNotice(source:.claude,question:card.question)
        noticeExpiry = Task { [weak self] in
            try? await Task.sleep(for:.seconds(22))
            if !Task.isCancelled { self?.hookNotice = nil }
        }
    }
    func openPrompt(_ prompt: PromptNotice) {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier:prompt.source.bundle).first {
            app.activate(options:[])
        }
        hookNotice = nil
        close()
    }
}
