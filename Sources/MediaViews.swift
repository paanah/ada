import SwiftUI

struct Cover: View {
    @ObservedObject var player: Player
    let size: CGFloat
    var body: some View {
        Group {
            if let image = player.artwork ?? player.sourceIcon {
                Image(nsImage:image).resizable().scaledToFill()
            } else {
                LinearGradient(colors:[.pink,.purple,.indigo],startPoint:.topLeading,endPoint:.bottomTrailing)
                    .overlay(Image(systemName:"music.note").font(.system(size:size*0.48,weight:.medium)))
            }
        }.frame(width:size,height:size)
            .clipShape(RoundedRectangle(cornerRadius:size*0.2))
            .accessibilityLabel(player.label)
    }
}

struct Waveform: View {
    @ObservedObject var wave: Wave
    @Environment(\.accessibilityReduceMotion) var reduced
    var body: some View {
        HStack(spacing:2) {
            ForEach(0..<5,id:\.self) { index in
                Capsule().frame(width:2.5,height:3+wave.levels[index]*15)
            }
        }.frame(width:22,height:20).foregroundStyle(Color.mint)
         .animation(reduced ? nil : .linear(duration:0.035),value:wave.levels)
    }
}

struct Scrubber: View {
    @ObservedObject var player: Player
    private final class Interaction: ObservableObject {
        @Published var drag: Double?
        @Published var hovering = false
    }
    @StateObject private var interaction = Interaction()
    let visible: Bool
    func time(_ value: Double) -> String {
        let n = Int(max(0,value))
        return n >= 3600 ? String(format:"%d:%02d:%02d",n/3600,n/60%60,n%60) : String(format:"%d:%02d",n/60,n%60)
    }
    var body: some View {
        if player.seekable && player.duration > 0 {
            TimelineView(.animation(minimumInterval:0.25,paused:!visible || !player.playing || interaction.drag != nil)) { tick in
                let total = player.duration
                let elapsed = min(total,interaction.drag ?? player.position(tick.date))
                VStack(spacing:0) {
                    GeometryReader { proxy in
                        let width = max(1,proxy.size.width)
                        let active = interaction.drag != nil || interaction.hovering
                        Capsule().fill(.white.opacity(0.22))
                            .overlay(alignment:.leading) {
                                Capsule().fill(.white.opacity(active ? 1 : 0.78)).frame(width:width*elapsed/total)
                            }
                            .frame(height:active ? 8 : 5)
                            .frame(height:20)
                            .contentShape(Rectangle())
                            .onHover { interaction.hovering = $0 }
                            .gesture(DragGesture(minimumDistance:0)
                                .onChanged { interaction.drag = total*min(1,max(0,$0.location.x/width)) }
                                .onEnded {
                                    player.seek(total*min(1,max(0,$0.location.x/width)))
                                    interaction.drag = nil
                                })
                            .accessibilityLabel("Playback position")
                            .accessibilityValue(time(elapsed))
                            .accessibilityAdjustableAction { player.seek(elapsed + ($0 == .increment ? 10 : -10)) }
                    }.frame(height:20)
                    HStack { Text(time(elapsed)); Spacer(); Text("−"+time(total-elapsed)) }
                        .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                }
            }.onChange(of:player.title) { interaction.drag = nil }
        }
    }
}

struct MediaSettings: View {
    @ObservedObject var player: Player
    @ObservedObject var wave: Wave
    var body: some View {
        Toggle("Live waveform for this playback",isOn:$player.visualize)
            .toggleStyle(.switch).disabled(!player.playing)
        Text("Uses System Audio Recording until pause or track change.")
            .font(.caption).foregroundStyle(.secondary)
        if wave.failed { Text("Check system audio permissions in Settings.").font(.caption).foregroundStyle(.orange) }
    }
}

// A playback indicator driven by Core Animation. No audio source or sampling.
struct PlaybackBars: NSViewRepresentable {
    @Environment(\.accessibilityReduceMotion) private var reduced
    final class Bars: NSView {
        var animating: Bool?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        func setMoving(_ moving: Bool) {
            guard animating != moving else { return }
            animating = moving
            wantsLayer = true
            layer?.sublayers?.forEach { $0.removeFromSuperlayer() }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for i in 0..<5 {
                let bar = CALayer()
                let height: CGFloat = [8,14,18,13,8][i]
                bar.frame = CGRect(x:0.75 + CGFloat(i)*4.5,y:10-height/2,width:2.5,height:height)
                bar.cornerRadius = 1.25
                bar.backgroundColor = NSColor.systemMint.cgColor
                layer?.addSublayer(bar)
                if moving {
                    let pulse = CAKeyframeAnimation(keyPath:"transform.scale.y")
                    pulse.values = [0.48,1.0,0.33,0.75,0.42,0.94,0.48]
                    pulse.calculationMode = .cubic
                    pulse.duration = [1.15,1.34,1.06,1.28,1.19][i]
                    pulse.timeOffset = Double(i)*0.22
                    pulse.repeatCount = .infinity
                    bar.add(pulse,forKey:"playing")
                }
            }
            CATransaction.commit()
        }
    }
    func makeNSView(context: Context) -> Bars { Bars(frame:NSRect(x:0,y:0,width:22,height:20)) }
    func updateNSView(_ view: Bars, context: Context) { view.setMoving(!reduced) }
}
