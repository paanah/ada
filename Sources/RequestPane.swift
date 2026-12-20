import SwiftUI

struct RequestPane: View {
    @ObservedObject var model: StateModel
    let card: Approval
    @State private var confirmRule = false
    @State private var selected: Int?
    private let mint = Color(red:0.68,green:0.97,blue:0.8)
    var body: some View {
        VStack(spacing:9) {
            HStack(spacing:8) {
                Image(systemName:card.question ? "questionmark.bubble.fill" : "hand.raised.fill").foregroundStyle(.orange)
                Text(card.test ? "Sample · " + card.source : card.source).fontWeight(.semibold)
                Text(card.tool).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                Spacer()
                if model.requests.count > 1 { Text("+\(model.requests.count - 1)").foregroundStyle(.orange) }
                Text(card.deadline,style:.timer).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                Button { model.reviewing = false } label: { Image(systemName:"chevron.down.circle.fill").font(.title2) }.help("Show Home")
            }.frame(height:24)
            ScrollView {
                VStack(alignment:.leading,spacing:6) {
                    if confirmRule, let rule = card.rule {
                        Text("Allow matching requests for this Claude session?").fontWeight(.semibold).foregroundStyle(.orange)
                        Text(verbatim:rule).font(.system(size:12,design:.monospaced))
                        Divider()
                    }
                    Text(verbatim:card.detail).font(.system(size:12,design:card.question ? .default : .monospaced))
                        .fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading)
                    if card.question {
                        ForEach(card.options.indices,id:\.self) { index in
                            Button { selected = index } label: {
                                HStack {
                                    Image(systemName:selected == index ? "checkmark.circle.fill" : "circle")
                                    Text(verbatim:card.options[index]).multilineTextAlignment(.leading)
                                    Spacer()
                                }.padding(6).contentShape(Rectangle())
                            }.foregroundStyle(selected == index ? mint : .white)
                        }
                    }
                }.padding(10).frame(maxWidth:.infinity,alignment:.leading)
            }.background(.white.opacity(0.075),in:RoundedRectangle(cornerRadius:12))
            HStack(spacing:8) {
                if confirmRule {
                    action("Back",.white) { confirmRule = false }
                    Spacer()
                    action("Allow for session",mint) { model.finish(card,"session") }
                } else {
                    action("In " + card.source,.white) { model.finish(card,"pass") }.help("Continue in " + card.source)
                    Spacer()
                    if card.question {
                        if !card.options.isEmpty {
                            action("Submit",mint) { if let selected { model.finish(card,"option-\(selected)") } }
                                .disabled(selected == nil).opacity(selected == nil ? 0.4 : 1)
                        }
                    } else {
                        action("Deny",.red) { model.finish(card,"deny") }
                        if card.rule != nil { action("Session…",.orange) { confirmRule = true } }
                        action("Approve",mint) { model.finish(card,"allow") }.help("Allow this request once")
                    }
                }
            }.frame(height:32)
        }.padding(.horizontal,19).padding(.top,7).padding(.bottom,15)
    }
    private func action(_ label:String,_ color:Color,_ perform:@escaping ()->Void) -> some View {
        Button(action:perform) {
            Text(label).font(.system(size:12,weight:.semibold)).lineLimit(1)
                .padding(.horizontal,13).frame(height:30)
                .foregroundStyle(color == mint ? .black : color)
                .background(color == mint ? mint : color.opacity(0.15),in:Capsule())
        }
    }
}
