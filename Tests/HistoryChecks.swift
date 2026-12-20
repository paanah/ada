import Foundation
import CryptoKit
@main struct HistoryChecks {
    static func main() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:folder) }
        let key = SymmetricKey(size:.bits256)
        let store = ClipStore(folder:folder,key:key)
        var history = History()
        let pinned = Clip(text:"private sample text",png:nil,preview:nil)
        history.add(pinned)
        history.togglePin(pinned.id)
        for n in 0..<120 { history.add(Clip(text:String(n),png:nil,preview:nil)) }
        precondition(history.items.count == 100 && history.items.first?.id == pinned.id)
        history.add(Clip(text:pinned.text,png:nil,preview:nil))
        precondition(history.pins == 1 && history.items[0].id == pinned.id)
        let png = Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
        history.add(Clip.picture(png)!)
        let first = history.items[2].id
        let last = history.items[99].id
        precondition(!history.move(pinned.id,to:first))
        precondition(!history.move(first,to:UUID()))
        precondition(history.move(first,to:last) && history.items.last?.id == first)
        precondition(history.move(last,to:history.items[2].id) && history.items[2].id == last)
        var group = history
        group.togglePin(first)
        precondition(group.move(pinned.id,to:first) && group.items.first?.id == pinned.id && group.pins == 2)
        try store.save(group)
        let pinnedReload = try store.load()!
        precondition(pinnedReload.items.map(\.id) == group.items.map(\.id))
        try store.save(history)
        var restored = try ClipStore(folder:folder,key:key).load()!
        precondition(restored.items.map(\.id) == history.items.map(\.id))
        precondition(restored.items[1].preview != nil && restored.items[1].png == png)
        precondition(restored.pins == 1 && restored.items[0].date == history.items[0].date)
        let raw = try Data(contentsOf:folder.appendingPathComponent(pinned.id.uuidString+".clip"))
        precondition(raw.range(of:Data(pinned.text!.utf8)) == nil)
        let inaccessible = try? ClipStore(folder:folder,key:SymmetricKey(size:.bits256)).load()
        precondition(inaccessible == nil)
        restored.clear(keepPins:true)
        try store.save(restored)
        var pinsOnly = try store.load()!
        precondition(pinsOnly.pins == 1 && pinsOnly.items.count == 1)
        pinsOnly.togglePin(pinned.id)
        precondition(pinsOnly.pins == 0)
        pinsOnly.clear(keepPins:false)
        try store.save(pinsOnly)
        let empty = try store.load()!
        precondition(empty.items.isEmpty)
        let files = try FileManager.default.contentsOfDirectory(atPath:folder.path)
        precondition(files == ["index.ada"])
        precondition(Approval("Claude|Edit") != nil && Approval("Codex|Shell") != nil && Approval("Codex|arbitrary") == nil)
        print("Encrypted restart, pin, image, retention and clear checks passed")
    }
}
