import Foundation
@main struct VideoIDChecks {
    static func main() {
        let key = "aqz-KE-bpKQ"
        for url in ["youtube.com/watch?v="+key,"https://www.youtube.com/watch?list=abc&v="+key+"&t=12s","https://youtu.be/"+key,"https://m.youtube.com/shorts/"+key,"https://music.youtube.com/watch?v="+key] {
            precondition(VideoID.parse(url) == key)
        }
        for url in ["https://youtube.com.example.com/watch?v="+key,"https://example.com/watch?v="+key,"https://youtube.com/watch?v=abc","https://example.com@youtube.com/watch?v="+key] {
            precondition(VideoID.parse(url) == nil)
        }
        precondition(VideoID.matches("Video adı","(345) Video  adı - YouTube"))
        precondition(!VideoID.matches("Video adı","Video adı 2 - YouTube"))
        precondition(!VideoID.matches("", " - YouTube"))
        print("Video ID checks passed")
    }
}
