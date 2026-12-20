import Foundation
@main struct Checks {
    static func main() {
        var clock = Countdown()
        let now = Date()
        clock.start(120, at: now)
        clock.pause(now.addingTimeInterval(30))
        precondition(clock.remaining(now.addingTimeInterval(999)) == 90)
        clock.start(90, at: now)
        precondition(clock.remaining(now.addingTimeInterval(100)) == 0)
        var history = History()
        for i in 0...104 { history.add(Clip(text: String(i), png: nil, preview: nil)) }
        precondition(history.items.count == 100 && history.items.last?.text == "5")
        history.add(history.items[5])
        precondition(history.items.first?.text == "99" && history.items.count == 100)
        precondition(!Clip.accepts([.init("org.nspasteboard.ConcealedType")]))
        let image = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
        precondition(Clip.picture(image)?.png == image)
        print("Checks passed")
    }
}
