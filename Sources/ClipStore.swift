import Foundation
import Security
import CryptoKit

// Only the encrypted index is rewritten when cards are reordered or pinned.
struct ClipStore: Sendable {
    let folder: URL
    let key: SymmetricKey
    private var index: URL { folder.appendingPathComponent("index.ada") }
    private func file(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString + ".clip") }
    private struct Entry: Codable {
        let id: UUID
        let date: Date
        let pinned: Bool
        let picture: Bool
    }
    enum Failure: Error { case key, data }

    static func local() throws -> Self {
        let base = try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
        var folder = base.appendingPathComponent("Ada/Clipboard",isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        let query: [String:Any] = [kSecClass as String:kSecClassGenericPassword,
            kSecAttrService as String:"az.panah.Ada.clipboard", kSecAttrAccount as String:"local-v1"]
        var result: CFTypeRef?
        var request = query
        request[kSecReturnData as String] = true
        let status = SecItemCopyMatching(request as CFDictionary,&result)
        if status == errSecSuccess, let raw = result as? Data, raw.count == 32 {
            return Self(folder:folder,key:SymmetricKey(data:raw))
        }
        guard status == errSecItemNotFound, !FileManager.default.fileExists(atPath:folder.appendingPathComponent("index.ada").path) else { throw Failure.key }
        let key = SymmetricKey(size:.bits256)
        var insert = query
        insert[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        insert[kSecAttrLabel as String] = "Ada Clipboard"
        guard SecItemAdd(insert as CFDictionary,nil) == errSecSuccess else { throw Failure.key }
        return Self(folder:folder,key:key)
    }
    private func write(_ payload: Data, to url: URL) throws {
        guard let sealed = try AES.GCM.seal(payload,using:key,authenticating:Data(url.lastPathComponent.utf8)).combined else { throw Failure.data }
        try sealed.write(to:url,options:.atomic)
    }
    private func read(_ url: URL) throws -> Data {
        let box = try AES.GCM.SealedBox(combined:Data(contentsOf:url))
        return try AES.GCM.open(box,using:key,authenticating:Data(url.lastPathComponent.utf8))
    }
    func load() throws -> History? {
        guard FileManager.default.fileExists(atPath:index.path) else { return nil }
        let entries = try JSONDecoder().decode([Entry].self,from:read(index))
        var history = History()
        for e in entries.reversed() {
            let bytes = try read(file(e.id))
            var card: Clip
            if e.picture {
                guard let image = Clip.picture(bytes) else { throw Failure.data }
                card = image
            } else {
                guard let text = String(data:bytes,encoding:.utf8) else { throw Failure.data }
                card = Clip(text:text,png:nil,preview:nil)
            }
            card.id = e.id
            card.date = e.date
            card.pinned = e.pinned
            guard history.add(card) else { throw Failure.data }
        }
        return history
    }
    func save(_ history: History) throws {
        let existing = try FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)
        let entries = try history.items.map { card in
            let url = file(card.id)
            if !FileManager.default.fileExists(atPath:url.path) {
                try write(card.png ?? Data((card.text ?? "").utf8),to:url)
            }
            return Entry(id:card.id,date:card.date,pinned:card.pinned,picture:card.png != nil)
        }
        try write(JSONEncoder().encode(entries),to:index)
        let kept = Set(entries.map { $0.id })
        for url in existing where url.pathExtension == "clip" {
            if let id = UUID(uuidString:url.deletingPathExtension().lastPathComponent), !kept.contains(id) {
                try FileManager.default.removeItem(at:url)
            }
        }
    }
}
