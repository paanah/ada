import SwiftUI

private let amber = Color(red: 1, green: 0.62, blue: 0.04)

extension StateModel {
    var running: Bool { clock.end != nil }
    var active: Bool { running || clock.paused > 0 }
    func toggleTimer() {
        if running { clock.pause() }
        else { clock.start(clock.paused > 0 ? clock.paused : minutes * 60) }
    }
    func choose(_ value: Int) {
        guard !active else { return }
        finished = false
        minutes = min(99, max(1, value))
    }
}

struct Overview: View {
    @ObservedObject var model: StateModel
    @ObservedObject var player: Player
    var body: some View {
        HStack(spacing: 18) {
            VStack(spacing: player.seekable ? 5 : 15) {
                Button { model.tab = 3 } label: {
                    HStack(spacing: 10) {
                        Cover(player:player,size:48)
                        VStack(alignment:.leading, spacing:2) {
                            Text(player.label).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                            Text(player.title.isEmpty ? "Music" : player.title).font(.system(size:15,weight:.semibold)).lineLimit(1)
                            Text(player.busy ? "Connecting…" : !player.message.isEmpty ? player.message : player.artist.isEmpty ? (player.playing ? "Playing" : "Paused") : player.artist)
                                .font(.callout).lineLimit(1).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName:"chevron.right").foregroundStyle(.secondary)
                    }.contentShape(Rectangle())
                }.help("Open media controls")
                Scrubber(player:player,visible:model.expanded)
                HStack(spacing: 27) {
                    Button { player.run(.previous) } label: { Image(systemName:"backward.fill") }.help("Previous")
                    Button { player.run(.toggle) } label: {
                        Image(systemName: player.playing ? "pause.fill" : "play.fill")
                            .frame(width:36,height:36).background(.white.opacity(0.13),in:Circle())
                    }.help(player.playing ? "Pause" : "Play")
                    Button { player.run(.next) } label: { Image(systemName:"forward.fill") }.help("Next")
                }.font(.system(size:17)).disabled(player.busy)
            }
            Divider().frame(height:124)
            RecentClips(model:model).frame(width:180,height:132,alignment:.top)
        }.padding(.horizontal,22).padding(.bottom,10)
    }
}

private struct RecentClips: View {
    @ObservedObject var model: StateModel
    @State private var hovered: UUID?
    let accent = Color(red:0.72,green:0.97,blue:0.78)

    var body: some View {
        VStack(alignment:.leading,spacing:4) {
            Button { model.tab = 0 } label: {
                HStack(spacing:6) {
                    Image(systemName:"doc.on.clipboard").foregroundStyle(accent)
                    Text(model.history.pins > 0 ? "Clipboard" : "Recently copied").fontWeight(.semibold)
                    Spacer(minLength:0)
                    Image(systemName:"chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                }.font(.system(size:12)).frame(height:22).contentShape(Rectangle())
            }.help("Open clipboard")
            if model.history.items.isEmpty {
                Button { model.tab = 0 } label: {
                    VStack(spacing:7) {
                        Image(systemName:"square.on.square").font(.system(size:21)).foregroundStyle(accent)
                        Text(model.enabled ? "Copy text or an image" : "Enable history")
                            .font(.callout.weight(.medium))
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                     .background(.white.opacity(0.055),in:RoundedRectangle(cornerRadius:13))
                }.help("Open clipboard")
            } else {
                ForEach(model.history.items.prefix(3)) { clip in
                    row(clip).zIndex(model.lift?.id == clip.id ? 5 : 0)
                }
            }
        }
    }

    func row(_ clip: Clip) -> some View {
        let text = String((clip.text ?? "").prefix(100)).trimmingCharacters(in:.whitespacesAndNewlines)
        let link = text.hasPrefix("https://") || text.hasPrefix("http://")
        let preview = link ? URLComponents(string:text)?.host ?? text : text
        let copied = model.copied == clip.id
        return Button { model.copy(clip) } label: {
            HStack(spacing:8) {
                if let image = clip.preview {
                    Image(decorative:image,scale:1).resizable().scaledToFill().frame(width:24,height:24)
                        .clipShape(RoundedRectangle(cornerRadius:6))
                } else {
                    Image(systemName:link ? "link" : "text.alignleft").font(.system(size:12,weight:.medium))
                        .foregroundStyle(link ? Color.cyan : Color.orange)
                        .frame(width:24,height:24)
                        .background((link ? Color.cyan : Color.orange).opacity(0.14),in:RoundedRectangle(cornerRadius:6))
                }
                Text(copied ? "Copied" : clip.png != nil ? "Image" : text.isEmpty ? "Text" : preview)
                    .font(.system(size:12,weight:.medium)).lineLimit(1).truncationMode(link ? .middle : .tail)
                Spacer(minLength:0)
                if clip.pinned && !copied && hovered != clip.id {
                    Image(systemName:"pin.fill").font(.caption).foregroundStyle(accent)
                }
                if copied || hovered == clip.id {
                    Image(systemName:copied ? "checkmark" : "doc.on.doc").font(.caption).foregroundStyle(accent)
                }
            }.padding(.horizontal,4).frame(height:31).contentShape(Rectangle())
             .background(.white.opacity(hovered == clip.id ? 0.11 : 0.045),in:RoundedRectangle(cornerRadius:9))
        }.help("Copy").onHover { inside in hovered = inside ? clip.id : nil }
         .contextMenu {
             Button(clip.pinned ? "Unpin" : "Pin") { model.history.togglePin(clip.id) }
             Button("Delete") { model.history.delete(clip.id) }
             MoveClipMenu(model:model,clip:clip,vertical:true)
         }
         .modifier(ClipDrag(model:model,clip:clip))
    }
}

private struct Dial: View {
    @ObservedObject var model: StateModel
    @Environment(\.accessibilityReduceMotion) var reduced
    var body: some View {
        TimelineView(.animation(minimumInterval: reduced ? 1 : 0.2, paused: !model.running || !model.expanded)) { context in
            let seconds = model.finished ? 0 : model.active ? model.clock.remaining(context.date) : model.minutes*60
            let left = model.clock.end?.timeIntervalSince(context.date) ?? Double(seconds)
            let fraction = max(0,min(1,left / Double(model.minutes*60)))
            ZStack {
                Circle().stroke(amber.opacity(0.15),lineWidth:5)
                Circle().trim(from:0,to:fraction)
                    .stroke(amber,style:StrokeStyle(lineWidth:5,lineCap:.round)).rotationEffect(.degrees(-90))
                Canvas { ctx, size in
                    ctx.translateBy(x:size.width/2,y:size.height/2)
                    for tick in 0..<60 {
                        let major = tick % 5 == 0
                        var mark = Path()
                        let radius = size.width/2-7
                        mark.move(to:CGPoint(x:0,y:-radius))
                        mark.addLine(to:CGPoint(x:0,y:-radius + (major ? 6 : 3)))
                        ctx.stroke(mark,with:.color(.white.opacity(major ? 0.6 : 0.2)),lineWidth:major ? 1.4 : 0.8)
                        ctx.rotate(by:.degrees(6))
                    }
                }
                VStack(spacing:4) {
                    Image(systemName: model.finished ? "bell.fill" : "timer").font(.system(size:14)).foregroundStyle(amber)
                    Text(String(format:"%02d:%02d",seconds/60,seconds%60))
                        .font(.system(size: 30,weight:.light,design:.rounded)).monospacedDigit()
                        .contentTransition(.numericText(countsDown:true))
                    Text(model.finished ? "Time’s up" : model.running ? "Remaining" : model.active ? "Pause" : "Timer")
                        .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                }
            }.padding(4)
        }
    }
}

private struct TimerButton: View {
    @ObservedObject var model: StateModel
    var body: some View {
        Button { model.toggleTimer() } label: {
            Image(systemName:model.running ? "pause.fill" : "play.fill")
                .font(.system(size:20,weight:.semibold)).foregroundStyle(.black)
                .frame(width:50,height:50).background(amber.gradient,in:Circle())
        }.help(model.running ? "Pause" : model.active ? "Resume" : "Start")
    }
}

struct TimerPanel: View {
    @ObservedObject var model: StateModel
    var body: some View {
        HStack(spacing:22) {
            Dial(model:model).frame(width:138,height:138)
            VStack(spacing:14) {
                if model.active {
                    if let end = model.clock.end {
                        HStack { Image(systemName:"bell.fill").foregroundStyle(amber); Text("Ends at"); Text(end,style:.time).bold() }
                    } else { Text("Timer paused").foregroundStyle(.secondary) }
                    HStack(spacing:24) {
                        Button { model.clock = Countdown() } label: {
                            Image(systemName:"xmark").font(.title2).frame(width:50,height:50).background(.white.opacity(0.12),in:Circle())
                        }.help("Reset")
                        TimerButton(model:model)
                    }
                } else {
                    HStack(spacing:8) {
                        ForEach([1,5,10,15,25,45],id:\.self) { n in
                            Button { model.choose(n) } label: {
                                Text("\(n)").font(.headline.monospacedDigit())
                                    .frame(width:36,height:36)
                                    .foregroundStyle(model.minutes == n ? amber : .white)
                                    .background(model.minutes == n ? amber.opacity(0.2) : .white.opacity(0.09),in:Circle())
                                    .overlay(Circle().strokeBorder(model.minutes == n ? amber : .clear,lineWidth:1))
                            }.help("\(n) minutes")
                        }
                    }
                    HStack(spacing:22) {
                        HStack(spacing:0) {
                            adjust(-1)
                            Text("\(model.minutes) min").font(.title3.weight(.medium)).monospacedDigit().frame(width:88)
                            adjust(1)
                        }.padding(.horizontal,4).background(.white.opacity(0.09),in:Capsule())
                        TimerButton(model:model)
                    }
                }
            }.frame(width:265)
        }.padding(.bottom,10)
    }
    func adjust(_ delta:Int) -> some View {
        Button { model.choose(model.minutes+delta) } label: {
            Image(systemName:delta < 0 ? "minus" : "plus").font(.title3).frame(width:44,height:46).contentShape(Rectangle())
        }.disabled(!(1...99).contains(model.minutes+delta))
    }
}
