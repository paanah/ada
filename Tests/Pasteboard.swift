import AppKit
@main struct PasteboardChecks {
    @MainActor static func main() async {
        let board = NSPasteboard.withUniqueName()
        let model = StateModel(board: board)
        board.clearContents()
        board.setString("Ada sınaq", forType: .string)
        model.startObserving()
        try? await Task.sleep(for: .milliseconds(600))
        precondition(model.history.items.first?.text == "Ada sınaq")
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
        board.clearContents()
        board.setData(png, forType: .png)
        try? await Task.sleep(for: .milliseconds(650))
        precondition(model.history.items.first?.png == png)
        model.copy(model.history.items[1])
        precondition(board.string(forType: .string) == "Ada sınaq")
        model.copy(model.history.items[0])
        precondition(board.data(forType: .png) == png)
        board.releaseGlobally()
        print("Clipboard checks passed")
    }
}
