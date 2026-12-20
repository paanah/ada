import Foundation
@main struct Checks {
    static func main() throws {
        typealias Object = [String:Any]
        func response(_ request:HookRequest, _ choice:String) throws -> Object {
            let root = try JSONSerialization.jsonObject(with:request.response(choice)!) as! Object
            let event = root["hookSpecificOutput"] as! Object
            precondition(event["hookEventName"] as? String == "PermissionRequest")
            return event["decision"] as! Object
        }
        var data:Object = ["hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":["command":"pwd"],
                           "permission_suggestions":[["type":"addRules","behavior":"allow","destination":"localSettings","rules":[["toolName":"Bash","ruleContent":"pwd"]]]]]
        let codex = HookRequest(source:"Codex",payload:data)!
        let claude = HookRequest(source:"Claude",payload:data)!
        precondition(codex.card.rule == nil && codex.response("session") == nil)
        let once = try response(codex,"allow")
        let deny = try response(claude,"deny")
        precondition(once.count == 1 && once["behavior"] as? String == "allow")
        precondition(deny["behavior"] as? String == "deny")
        precondition(claude.response("pass") == nil && codex.response("option-1") == nil)
        let session = try response(claude,"session")
        let updates = session["updatedPermissions"] as! [Object]
        precondition(updates.count == 1 && updates[0]["destination"] as? String == "session")
        data["permission_suggestions"] = [["type":"setMode","mode":"auto"]]
        precondition(HookRequest(source:"Claude",payload:data)?.card.rule == nil)
        data["tool_name"] = "AskUserQuestion"
        var q:Object = ["question":"Color?","options":[["label":"Blue"],["label":"Green"]]]
        data["tool_input"] = ["questions":[q]]
        let ask = HookRequest(source:"Claude",payload:data)!
        let result = try response(ask,"option-1")
        let args = result["updatedInput"] as! Object
        precondition((args["answers"] as! [String:String])["Color?"] == "Green")
        precondition(ask.response("allow") == nil && ask.response("option-2") == nil)
        q["multiSelect"] = true
        data["tool_input"] = ["questions":[q]]
        precondition(HookRequest(source:"Claude",payload:data)?.response("option-1") == nil)
        data["hook_event_name"] = "PreToolUse"
        precondition(HookRequest(source:"Codex",payload:data) == nil)
        let notification: Object = ["hook_event_name":"Notification","notification_type":"permission_prompt"]
        let passive = Approval.notice(source:"Claude",payload:notification,test:true)
        precondition(passive?.interactive == false && passive?.detail.isEmpty == true)
        precondition(HookRequest(source:"Claude",payload:notification) == nil)
        precondition(Approval.notice(source:"Claude",payload:["hook_event_name":"Notification","notification_type":"idle_prompt"],test:true) == nil)
        precondition(Approval.notice(source:"Codex",payload:notification,test:true) == nil)
        print("Permission decisions, session scope, questions and fallback passed")
    }
}
