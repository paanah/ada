import Foundation

@main struct Notify {
    static func main() {
        let args = CommandLine.arguments
        guard args.count == 2 || (args.count == 3 && args[2] == "--sample") else { return }
        let sample = args.count == 3
        var data = Data()
        while let chunk = try? FileHandle.standardInput.read(upToCount:65536), !chunk.isEmpty {
            guard data.count + chunk.count <= 1_048_576 else { return }
            data.append(chunk)
        }
        guard let input = try? JSONSerialization.jsonObject(with:data) as? [String:Any] else { return }
        let request = HookRequest(source:args[1],payload:input,test:sample)
        guard let card = request?.card ?? Approval.notice(source:args[1],payload:input,test:sample),
              let packet = try? JSONEncoder().encode(card), packet.count <= 100000 else { return }
        let fd = ApprovalChannel.socketFD()
        guard fd >= 0 else { return }
        defer { close(fd) }
        guard ApprovalChannel.address({connect(fd,$0,$1)}) == 0,
              ApprovalChannel.trusted(fd,identifier:"az.panah.Ada"),
              ApprovalChannel.sendLine(packet,fd:fd),
              let request,
              let reply = ApprovalChannel.line(fd,seconds:46,limit:128),
              request.card.deadline > Date(),
              let choice = String(data:reply,encoding:.utf8),
              let result = request.response(choice) else { return }
        FileHandle.standardOutput.write(result)
    }
}
