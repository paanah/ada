import Foundation

extension StateModel {
    func keepReviewOpen() {
        guard expanded, approval != nil else { return }
        pinned = true
        reviewing = true
    }

    func listenApprovals() {
        DispatchQueue.global(qos:.utility).async { [weak self] in
            let path = ApprovalChannel.folder
            if mkdir(path,0o700) != 0 && errno != EEXIST { return }
            var meta = stat()
            guard lstat(path,&meta) == 0, meta.st_uid == getuid(), meta.st_mode & 0o170777 == 0o040700 else { return }
            let server = ApprovalChannel.socketFD()
            guard server >= 0 else { return }
            defer { Darwin.close(server) }
            let probe = ApprovalChannel.socketFD()
            guard probe >= 0 else { return }
            let live = ApprovalChannel.address { connect(probe,$0,$1) } == 0
            Darwin.close(probe)
            if live { return }
            _ = unlink(ApprovalChannel.path)
            guard ApprovalChannel.address({bind(server,$0,$1)}) == 0, listen(server,8) == 0 else { return }
            while true {
                let client = accept(server,nil,nil)
                if client < 0 { if errno == EINTR { continue }; return }
                _ = fcntl(client,F_SETFD,FD_CLOEXEC)
                var yes: Int32 = 1
                setsockopt(client,SOL_SOCKET,SO_NOSIGPIPE,&yes,socklen_t(MemoryLayout.size(ofValue:yes)))
                guard ApprovalChannel.trusted(client,identifier:"az.panah.AdaNotify"),
                      let raw = ApprovalChannel.line(client,seconds:2,limit:100000),
                      let card = try? JSONDecoder().decode(Approval.self,from:raw),
                      (0...46).contains(card.deadline.timeIntervalSinceNow) else { Darwin.close(client); continue }
                Task { @MainActor [weak self] in
                    guard let self, self.requests.count < 8 else { Darwin.close(client); return }
                    if card.detail.isEmpty {
                        Darwin.close(client)
                        self.receivedNotice(card)
                        return
                    }
                    if card.source == "Claude" { self.hookNotice = nil }
                    self.requests.append(card)
                    self.clients[card.id] = client
                    self.monitorRequest(card)
                }
            }
        }
    }
    private func monitorRequest(_ card:Approval) {
        Task { [weak self] in
            while let self, let fd = self.clients[card.id] {
                var event = pollfd(fd:fd,events:Int16(POLLIN),revents:0)
                if card.deadline <= Date() || poll(&event,1,0) != 0 {
                    self.finish(card,"pass")
                    return
                }
                try? await Task.sleep(for:.milliseconds(350))
            }
        }
    }
    func finish(_ card:Approval,_ choice:String) {
        guard let fd = clients.removeValue(forKey:card.id) else { return }
        defer { Darwin.close(fd) }
        let current = approval?.id == card.id
        let sent = current && card.deadline > Date() &&
            ApprovalChannel.sendLine(Data(choice.utf8),fd:fd)
        requests.removeAll { $0.id == card.id }
        if current {
            let reviewingCard = reviewing
            reviewing = false
            if sent && choice != "pass" { close() }
            else if reviewingCard { close() }
        }
    }
}
