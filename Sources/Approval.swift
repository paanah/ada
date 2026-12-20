import Foundation

struct Approval: Codable, Sendable, Identifiable {
    let id: UUID
    let source: String
    let tool: String
    let detail: String
    let rule: String?
    let options: [String]
    let question: Bool
    let deadline: Date
    let test: Bool
    var interactive: Bool { !detail.isEmpty && (!question || !options.isEmpty) }

    init?(_ wire: String) {
        let fields = wire.split(separator:"|")
        guard fields.count == 2, ["Codex","Claude"].contains(fields[0]),
              ["Shell","Edit","Write","Read","MCP","Tool","Web"].contains(fields[1]) else { return nil }
        self.init(source:String(fields[0]),tool:String(fields[1]),detail:"")
    }
    init(source:String,tool:String,detail:String,rule:String? = nil,options:[String] = [],question:Bool = false,test:Bool = false) {
        self.id = UUID()
        self.source = source
        self.tool = tool
        self.detail = detail
        self.rule = rule
        self.options = options
        self.question = question
        self.deadline = Date().addingTimeInterval(45)
        self.test = test
    }
}

struct HookRequest {
    typealias Object = [String:Any]
    let card: Approval
    let input: Object
    let update: Object?
    let questionText: String?

    init?(source:String, payload:Object, test:Bool = false) {
        guard ["Claude","Codex"].contains(source), payload["hook_event_name"] as? String == "PermissionRequest",
              let tool = payload["tool_name"] as? String, !tool.isEmpty, tool.count <= 128,
              let args = payload["tool_input"] as? Object, !args.isEmpty else { return nil }
        input = args
        let cwd = payload["cwd"] as? String ?? ""
        let prefix = cwd.isEmpty ? "" : cwd + "\n"
        var rule: String?
        var suggested: Object?
        if source == "Claude", let suggestions = payload["permission_suggestions"] as? [Object] {
            for item in suggestions {
                guard item["type"] as? String == "addRules", item["behavior"] as? String == "allow",
                      let rules = item["rules"] as? [Object], rules.count == 1,
                      rules[0]["toolName"] as? String == tool,
                      let scope = rules[0]["ruleContent"] as? String, !scope.isEmpty, scope.count <= 200,
                      !["*", "**", "/*", "/**"].contains(scope), !scope.contains("\n") else { continue }
                rule = tool + "(" + scope + ")"
                suggested = ["type":"addRules","behavior":"allow","destination":"session",
                             "rules":[["toolName":tool,"ruleContent":scope]]]
                break
            }
        }
        if tool == "AskUserQuestion" || tool == "request_user_input" {
            let questions = args["questions"] as? [Object] ?? []
            let first = questions.first
            let title = first?["question"] as? String ?? "Answer in " + source
            let options = first?["options"] as? [Object] ?? []
            let labels = options.compactMap { $0["label"] as? String }
            let simple = source == "Claude" && tool == "AskUserQuestion" && questions.count == 1 &&
                first?["multiSelect"] as? Bool != true && (2...4).contains(labels.count) &&
                labels.count == options.count && Set(labels).count == labels.count &&
                labels.allSatisfy { !$0.isEmpty && $0.count < 80 } && first?["question"] != nil
            questionText = simple ? title : nil
            let details = options.map { ($0["label"] as? String ?? "") + " — " + ($0["description"] as? String ?? "") }
            card = Approval(source:source,tool:"Question",detail:([title]+details).joined(separator:"\n"),
                            options:simple ? labels : [],question:true,test:test)
            update = nil
            return
        }
        guard tool != "ExitPlanMode", let raw = try? JSONSerialization.data(withJSONObject:args,options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]),
              let json = String(data:raw,encoding:.utf8) else { return nil }
        let detail = prefix + json
        guard detail.utf8.count <= 60000 else { return nil }
        questionText = nil
        update = suggested
        card = Approval(source:source,tool:tool,detail:detail,rule:rule,test:test)
    }

    func response(_ choice:String) -> Data? {
        var decision: Object = ["behavior":"allow"]
        switch choice {
        case "allow" where !card.question: break
        case "deny" where !card.question: decision = ["behavior":"deny"]
        case "session" where !card.question:
            guard let update, card.source == "Claude" else { return nil }
            decision["updatedPermissions"] = [update]
        default:
            guard let questionText, choice.hasPrefix("option-"), let n = Int(choice.dropFirst(7)),
                  card.options.indices.contains(n) else { return nil }
            var answer = input
            answer["answers"] = [questionText:card.options[n]]
            decision["updatedInput"] = answer
        }
        return try? JSONSerialization.data(withJSONObject:["hookSpecificOutput":["hookEventName":"PermissionRequest","decision":decision]])
    }
}

extension Approval {
    static func notice(source:String,payload:[String:Any],test:Bool) -> Approval? {
        guard source == "Claude", let event = payload["hook_event_name"] as? String else { return nil }
        if event == "Notification" {
            guard let kind = payload["notification_type"] as? String,
                  ["permission_prompt","agent_needs_input"].contains(kind) else { return nil }
            return Approval(source:source,tool:"Review",detail:"",question:kind == "agent_needs_input",test:test)
        }
        guard event == "PermissionRequest" else { return nil }
        return Approval(source:source,tool:"Review",detail:"",question:payload["tool_name"] as? String == "AskUserQuestion",test:test)
    }
}
