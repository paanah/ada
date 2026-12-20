import Foundation

enum VideoID {
    static func normalized(_ title: String) -> String {
        var s = title.trimmingCharacters(in:.whitespacesAndNewlines)
        if s.hasSuffix(" - YouTube") {
            s.removeLast(" - YouTube".count)
            s = s.replacingOccurrences(of: #"^\([0-9]+\)\s+"#, with:"",options:.regularExpression)
        }
        return s.split(whereSeparator: { $0.isWhitespace }).joined(separator:" ").lowercased()
    }

    static func matches(_ title: String, _ caption: String) -> Bool {
        let key = normalized(title)
        return !key.isEmpty && normalized(caption) == key
    }

    static func parse(_ raw: String) -> String? {
        let value = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard let url = URLComponents(string:value.contains("://") ? value : "https://"+value),
              let host = url.host?.lowercased(), ["https","http"].contains(url.scheme),
              url.user == nil, url.password == nil else { return nil }
        let parts = url.path.split(separator:"/")
        var key: String?
        if host == "youtu.be" { key = parts.first.map(String.init) }
        else if ["www.youtube.com","youtube.com","m.youtube.com","music.youtube.com"].contains(host) {
            if url.path == "/watch" { key = url.queryItems?.first { $0.name == "v" }?.value }
            else if parts.count == 2 && ["shorts","live","embed"].contains(parts[0]) { key = String(parts[1]) }
        }
        guard let key, key.range(of:"^[a-zA-Z0-9_-]{11}$",options:.regularExpression) != nil else { return nil }
        return key
    }
}
