import Foundation
import Security
import Darwin

// Each request has one local connection. Verify the signed peer before sending any input or reply.
enum ApprovalChannel {
    static let folder = "/private/tmp/az.panah.Ada-\(getuid())"
    static let path = folder + "/requests.sock"
    static func socketFD() -> Int32 {
        let fd = socket(AF_UNIX,SOCK_STREAM,0)
        guard fd >= 0 else { return -1 }
        var yes: Int32 = 1
        setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&yes,socklen_t(MemoryLayout.size(ofValue:yes)))
        _ = fcntl(fd,F_SETFD,FD_CLOEXEC)
        return fd
    }
    static func address(_ operation:(UnsafePointer<sockaddr>,socklen_t)->Int32) -> Int32 {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        withUnsafeMutableBytes(of:&addr.sun_path) { bytes in
            bytes.copyBytes(from:path.utf8)
        }
        return withUnsafePointer(to:&addr) { ptr in
            ptr.withMemoryRebound(to:sockaddr.self,capacity:1) { operation($0,socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
    }
    static func trusted(_ fd:Int32, identifier:String) -> Bool {
        var uid:uid_t = 0, gid:gid_t = 0
        var pid:pid_t = 0
        var size = socklen_t(MemoryLayout.size(ofValue:pid))
        guard getpeereid(fd,&uid,&gid) == 0, uid == getuid(),
              getsockopt(fd,SOL_LOCAL,LOCAL_PEERPID,&pid,&size) == 0, pid > 0 else { return false }
        var code: SecCode?, own: SecCode?, ownStatic:SecStaticCode?, info:CFDictionary?, req:SecRequirement?
        guard SecCodeCopySelf([], &own) == errSecSuccess, let own,
              SecCodeCopyStaticCode(own,[],&ownStatic) == errSecSuccess, let ownStatic,
              SecCodeCopySigningInformation(ownStatic,SecCSFlags(rawValue:kSecCSSigningInformation),&info) == errSecSuccess,
              let team = (info as? [String:Any])?[kSecCodeInfoTeamIdentifier as String] as? String,
              team.range(of:"^[A-Z0-9]{10}$",options:.regularExpression) != nil,
              SecCodeCopyGuestWithAttributes(nil,[kSecGuestAttributePid as String:pid] as CFDictionary,[],&code) == errSecSuccess, let code else { return false }
        let rule = "anchor apple generic and identifier \"\(identifier)\" and certificate leaf[subject.OU] = \"\(team)\""
        return SecRequirementCreateWithString(rule as CFString,[],&req) == errSecSuccess && SecCodeCheckValidity(code,[],req) == errSecSuccess
    }
    static func sendLine(_ data:Data,fd:Int32) -> Bool {
        var packet = data
        packet.append(10)
        return packet.withUnsafeBytes { buf in
            var offset = 0
            while offset < buf.count {
                let n = Darwin.send(fd,buf.baseAddress!.advanced(by:offset),buf.count-offset,0)
                if n <= 0 { return false }
                offset += n
            }
            return true
        }
    }
    static func line(_ fd:Int32,seconds:Int,limit:Int) -> Data? {
        let end = Date().addingTimeInterval(Double(seconds))
        var bytes = [UInt8](repeating:0,count:8192), result = Data()
        while result.count <= limit {
            var p = pollfd(fd:fd,events:Int16(POLLIN),revents:0)
            let left = end.timeIntervalSinceNow
            guard left > 0, poll(&p,1,Int32(min(left,60)*1000)) > 0 else { return nil }
            let n = recv(fd,&bytes,bytes.count,0)
            guard n > 0 else { return nil }
            if let i = bytes[..<n].firstIndex(of:10) {
                result.append(contentsOf:bytes[..<i])
                return result.count <= limit ? result : nil
            }
            result.append(contentsOf:bytes[..<n])
        }
        return nil
    }
}
