import SwiftUI

private let lime = Color(red: 0.72, green: 0.97, blue: 0.78)

struct Island: View {
    @ObservedObject var model: StateModel
    @Namespace private var selection
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    var body: some View {
        let open = model.expanded

        VStack(spacing: 0) {
            Group {
                ZStack {
                    ForEach([false, true], id: \.self) { wide in
                        StatusLine(model: model, meters: model.meters, player: model.player, wide: wide)
                            .opacity(wide == open ? 1 : 0)
                            .accessibilityHidden(wide != open)
                    }
                }
                .frame(width: model.fullWidth, height: model.inset)
                .contentShape(Rectangle())
                .onTapGesture {
                    if model.approval == nil, let prompt = model.prompt { model.openPrompt(prompt) }
                    else if open && model.approval != nil { model.keepReviewOpen() }
                    else if open { model.close() } else { model.open() }
                }
            }
            Group {
                if let card = model.approval, model.reviewing {
                    RequestPane(model:model,card:card).id(card.id)
                } else {
                    controls
                }
            }
            .frame(width: model.fullWidth, height: model.bodyHeight)
            .opacity(open ? 1 : 0)
            .allowsHitTesting(open)
            .accessibilityHidden(!open)
        }
        .frame(width: model.fullWidth, height: model.inset + model.bodyHeight, alignment: .top)
        .onChange(of:model.tab) { model.confirmClear = false }
        .background(LinearGradient(colors: [.black, Color(white: 0.065)],startPoint:.top,endPoint:.bottom))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .buttonStyle(.plain).foregroundStyle(.white).tint(lime).preferredColorScheme(.dark)
    }
    var controls: some View {
                VStack(spacing: 0) {
                    HStack(spacing: 3) {
                        HStack(spacing: 0) {
                        tab("Home", "square.grid.2x2.fill", 4)
                        tab("Music", "music.note", 3)
                        tab("Timer", "timer", 1)
                        tab("Clipboard", "doc.on.clipboard", 0)
                        }.padding(3).background(.white.opacity(0.065), in: Capsule())
                        Spacer()
                        if model.tab == 0 && !model.confirmClear {
                            if model.enabled || !model.storageError.isEmpty { Button { model.refresh() } label: { Image(systemName:"arrow.clockwise") }.help("Refresh clipboard") }
                            if !model.history.items.isEmpty {
                                Button { model.confirmClear = true } label: { Image(systemName:"trash") }.help("Clear history")
                            }
                        }
                        Button { model.pinned.toggle() } label: {
                            Image(systemName: model.pinned ? "pin.fill" : "pin").foregroundStyle(model.pinned ? lime : .white)
                        }.help("Keep open")
                        Button { model.tab = 2 } label: { Image(systemName: "gearshape") }.help("Settings")
                        Button { model.close() } label: { Image(systemName: "xmark.circle.fill") }.help("Close")
                    }.font(.system(size: 12, weight: .medium)).buttonStyle(SoftButton()).padding(.horizontal, 15).frame(height: 42)
                    Group {
                        switch model.tab {
                        case 4: Overview(model: model, player: model.player)
                        case 1: TimerPanel(model: model)
                        case 2: ScrollView { settings.padding(.horizontal,22).padding(.vertical,5) }.controlSize(.small).padding(.bottom,8)
                        case 3: MusicPane(player: model.player,visible: model.expanded)
                        default:
                            VStack(spacing: 0) {
                                if model.confirmClear { clearPrompt }
                                else {
                                    let alert = model.storageError.isEmpty ? model.notice : model.storageError
                                    if !alert.isEmpty { Text(alert).font(.caption).foregroundStyle(.orange) }
                                    shelf
                                }
                            }
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                     .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: model.tab)
                }
    }
    func tab(_ title: String, _ icon: String, _ index: Int) -> some View {
        Button { withAnimation(reduceMotion ? nil : .smooth(duration: 0.24)) { model.tab = index } } label: {
            HStack(spacing: 5) { Image(systemName: icon); Text(title) }.fixedSize().padding(.horizontal, 8).padding(.vertical, 6)
                .foregroundStyle(model.tab == index ? .white : Color(white: 0.68))
                .background {
                    if model.tab == index {
                        Capsule().fill(.white.opacity(0.16))
                            .overlay(Capsule().strokeBorder(.white.opacity(0.12),lineWidth: 0.6))
                            .matchedGeometryEffect(id: "tab", in: selection)
                    }
                }
        }
    }
    var clearPrompt: some View {
        VStack(spacing:10) {
            Image(systemName:"trash.circle.fill").font(.system(size:26)).foregroundStyle(.red)
            Text("Clear clipboard history?").font(.headline)
            Text(model.history.pins > 0 ? "Clear All also deletes pinned items. This can’t be undone." : "Saved items will be deleted. This can’t be undone.")
                .font(.callout).foregroundStyle(.secondary)
            HStack(spacing:10) {
                Button("Cancel") { model.confirmClear = false }.keyboardShortcut(.cancelAction)
                if model.history.pins > 0 && model.history.pins < model.history.items.count {
                    Button("Keep Pinned") { model.clearHistory(keepPins:true) }
                }
                Button("Clear All",role:.destructive) { model.clearHistory(keepPins:false) }.tint(.red)
            }.buttonStyle(.bordered).controlSize(.regular)
        }.padding(.bottom,6)
    }
    @ViewBuilder var shelf: some View {
        if model.history.items.isEmpty {
            VStack(spacing: 7) {
                Image(systemName: "rectangle.on.rectangle.angled").font(.system(size: 23)).foregroundStyle(lime)
                Text(model.enabled ? "Copy text or an image" : "Keep your clipboard history").font(.title3.bold())
                Text(model.enabled ? "Click a card to copy it again." : "Up to 100 items saved on this Mac, including sensitive text.").foregroundStyle(.secondary)
                if !model.enabled {
                    Button("Enable history") { model.enabled = true }
                        .padding(.horizontal, 16).padding(.vertical, 8).foregroundStyle(.black).background(lime, in: Capsule())
                }
            }
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                // The mouse-down view must survive scrolling beyond the original slot.
                HStack(spacing: 16) {
                    ForEach(model.history.items) { clip in
                        card(clip).zIndex(model.lift?.id == clip.id ? 5 : 0)
                    }
                }.padding(.horizontal, 18).background { ShelfWheel() }
            }.background(alignment: .top) { Rectangle().fill(.white.opacity(0.22)).frame(height: 1).padding(.top, model.notice.isEmpty ? 13 : 5) }
        }
    }
    func card(_ clip: Clip) -> some View {
        VStack(spacing: 0) {
            Capsule().fill(.white.opacity(0.24)).frame(width: 1.5, height: 18).overlay(alignment: .top) { Circle().fill(.gray.gradient).frame(width: 6, height: 6) }
            Button { model.copy(clip) } label: {
                VStack(alignment: .leading, spacing: 6) {
                    if let image = clip.preview {
                        Image(decorative: image, scale: 1).resizable().scaledToFill().frame(width: 110,height: 67).clipped().cornerRadius(8)
                    } else {
                        Text(verbatim:String((clip.text ?? "").prefix(240))).font(.system(size: 13, weight: .medium)).lineSpacing(2).multilineTextAlignment(.leading).frame(width: 110, height: 67, alignment: .topLeading).clipped()
                    }
                    Divider()
                    HStack {
                        Image(systemName: clip.png == nil ? "text.alignleft" : "photo")
                        if model.copied == clip.id { Text("Copied") }
                        else { Text(clip.date, style: .time) }
                        Spacer()
                    }.font(.caption.weight(.medium)).foregroundStyle(model.copied == clip.id ? lime : .white.opacity(0.62))
                }.padding(10).frame(width: 130,height: 113).foregroundStyle(.white)
                 .background(LinearGradient(colors:[Color(white:0.19),Color(white:0.13)],startPoint:.top,endPoint:.bottom),in:RoundedRectangle(cornerRadius:16,style:.continuous))
                 .overlay { RoundedRectangle(cornerRadius:16,style:.continuous).strokeBorder(.white.opacity(0.13),lineWidth:0.75) }
            }.help("Copy")
            .overlay(alignment:.bottomTrailing) {
                Button { model.history.togglePin(clip.id) } label: {
                    Image(systemName:clip.pinned ? "pin.fill" : "pin")
                        .font(.system(size:11,weight:.semibold)).foregroundStyle(clip.pinned ? lime : .white.opacity(0.55))
                        .frame(width:26,height:26).contentShape(Rectangle())
                }.help(clip.pinned ? "Unpin" : "Pin").accessibilityLabel(clip.pinned ? "Unpin" : "Pin")
                .padding(3)
            }.contextMenu {
                Button(clip.pinned ? "Unpin" : "Pin") { model.history.togglePin(clip.id) }
                Button("Delete") { model.history.delete(clip.id) }
                MoveClipMenu(model:model,clip:clip,vertical:false)
            }.modifier(ClipDrag(model:model,clip:clip))
        }
    }
    var settings: some View {
        VStack(alignment: .leading, spacing: 5) {
            MediaSettings(player:model.player,wave:model.player.wave)
            ControlSettings(meters: model.meters)
            Toggle("Detect ChatGPT and Claude prompt buttons",isOn:$model.watchPrompts).toggleStyle(.switch)
            Toggle("Save copied text and images", isOn: $model.enabled).toggleStyle(.switch)
            Text("Pausing keeps saved items. Sensitive text may be included.").foregroundStyle(.secondary)
            if !model.storageError.isEmpty { Text(model.storageError).foregroundStyle(.orange) }
            Button("Quit Ada") { NSApp.terminate(nil) }.foregroundStyle(lime)
        }
    }
}

struct TimerLabel: View {
    let clock: Countdown
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let seconds = clock.remaining(context.date)
            Text(String(format: "%02d:%02d",seconds/60,seconds%60)).monospacedDigit()
        }
    }
}

private struct SoftButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.frame(minWidth: 26, minHeight: 30).contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.55 : 1)
    }
}

private struct StatusLine: View {
    @ObservedObject var model: StateModel
    @ObservedObject var meters: Meters
    @ObservedObject var player: Player
    @Environment(\.accessibilityReduceMotion) var reduced
    let wide: Bool
    var timed: Bool { model.finished || model.clock.end != nil || model.clock.paused > 0 }
    var body: some View {
        ZStack {
            if let kind = meters.flash {
                let light = kind == "light"
                let level = (light ? meters.light : meters.sound) ?? 0
                let icon = light ? (level < 40 ? "sun.min.fill" : "sun.max.fill") :
                    (level == 0 ? "speaker.slash.fill" : level < 34 ? "speaker.wave.1.fill" : level < 67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill")
                HStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Image(systemName: icon).contentTransition(.symbolEffect(.replace)).frame(width:22)
                            .foregroundStyle(light ? Color.yellow : .white)
                        Text("\(level)%").lineLimit(1).fixedSize().monospacedDigit().contentTransition(.numericText())
                    }
                    Spacer(minLength: 0)
                    Capsule().fill(.white.opacity(0.24)).frame(width: 82,height: 5)
                        .overlay(alignment:.leading) {
                            Capsule().fill(.white).frame(width: 82 * CGFloat(level)/100, height:5)
                        }
                }.padding(.horizontal, 16)
                 .animation(reduced ? nil : .smooth(duration: 0.15),value: level)
                 .id(kind)
            } else if let approval = model.approval {
                HStack(spacing:4) {
                    Image(systemName:"hand.raised.fill").foregroundStyle(.orange)
                    Text(approval.source).bold()
                    Spacer(minLength:0)
                    Text(approval.question && !approval.options.isEmpty ? "Answer" : "Review").bold()
                    Text(approval.deadline,style:.timer).monospacedDigit().fixedSize().foregroundStyle(.orange)
                    Image(systemName:"chevron.down.circle.fill").foregroundStyle(.orange)
                }.font(.system(size:11,weight:.medium)).lineLimit(1)
                 .padding(.horizontal,wide ? 22 : 10)
                 .help("Review request from " + approval.source)
            } else if let notice = model.prompt {
                HStack(spacing:5) {
                    Image(systemName:notice.question ? "questionmark.bubble.fill" : "hand.raised.fill").foregroundStyle(.orange)
                    Text(notice.question ? "Question" : "Permission").bold()
                    Spacer(minLength:0)
                    Text("Open in " + notice.source.rawValue).foregroundStyle(.orange)
                    Image(systemName:"arrow.up.forward").foregroundStyle(.orange)
                }.font(.system(size:11,weight:.medium)).lineLimit(1)
                 .padding(.horizontal,wide ? 22 : 10)
                 .help("Open " + notice.source.rawValue)
            } else {
                HStack {
                    if player.playing {
                        Cover(player:player,size:min(22,model.inset-6))
                    } else if timed { Image(systemName:"timer").foregroundStyle(.orange) }
                    Spacer(minLength: 0)
                    if model.finished {
                        Button { model.finished = false } label: { Image(systemName:"bell.fill").foregroundStyle(.orange) }
                    } else if timed {
                        TimerLabel(clock:model.clock).foregroundStyle(.orange)
                    }
                    if player.playing {
                        if player.visualize {
                            Waveform(wave:player.wave)
                        } else {
                            PlaybackBars().frame(width:22,height:20).accessibilityLabel("Playing")
                        }
                    }
                }.padding(.horizontal, wide ? 24 : 10)
            }
        }.frame(width: wide ? model.fullWidth : model.compactWidth)
         .font(.system(size: 13,weight:.semibold,design:.rounded))
         .animation(reduced ? nil : .easeOut(duration:0.16),value:meters.flash)
    }
}

private struct ControlSettings: View {
    @ObservedObject var meters: Meters
    var body: some View {
        Toggle("Control volume and brightness keys", isOn:$meters.custom).toggleStyle(.switch)
        if meters.custom && !meters.controlling {
            Button("Open Accessibility settings") {
                requestControls()
            }.foregroundStyle(lime)
        }
    }
}

private struct MusicPane: View {
    @ObservedObject var player: Player
    let visible: Bool
    var body: some View {
        HStack(spacing: 24) {
            Cover(player:player,size:118)
            VStack(alignment: .leading,spacing: 3) {
                HStack {
                    if !player.mediaID.isEmpty {
                        Text(player.label).foregroundStyle(lime)
                    } else {
                        ForEach(Player.Source.allCases, id: \.self) { source in
                            if source.installed {
                                Button(source == .apple ? "Apple Music" : "Spotify") { player.reset(); player.source = source }
                                    .foregroundStyle(player.source == source ? lime : .secondary)
                            }
                        }
                    }
                    Button { player.run(.refresh) } label: { Image(systemName:"arrow.clockwise") }.help("Refresh media")
                }.font(.subheadline.bold())
                Text(player.title.isEmpty ? "No media selected" : player.title).font(.title3.bold()).lineLimit(1)
                Text(player.busy ? "Connecting…" : !player.message.isEmpty ? player.message : player.artist.isEmpty ? (player.playing ? "Playing" : "Press play to start") : player.artist)
                    .foregroundStyle(.secondary).lineLimit(1)
                Scrubber(player:player,visible:visible)
                HStack(spacing: 21) {
                    if player.seekable {
                        Button { player.seek(player.position()-10) } label: { Image(systemName:"gobackward.10") }
                    }
                    Button { player.run(.previous) } label: { Image(systemName:"backward.fill") }
                    Button { player.run(.toggle) } label: {
                        Image(systemName: player.playing ? "pause.fill" : "play.fill")
                            .foregroundStyle(.black).frame(width:36,height:36).background(lime,in:Circle())
                    }
                    Button { player.run(.next) } label: { Image(systemName:"forward.fill") }
                    if player.seekable {
                        Button { player.seek(player.position()+10) } label: { Image(systemName:"goforward.10") }
                    }
                }.font(.title3)
            }.disabled(player.busy).frame(maxWidth:.infinity,alignment:.leading)
        }.padding(.horizontal,22).padding(.bottom,8)
    }
}
