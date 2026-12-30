import Foundation

/// One request to the runner: a JSON line out, then a JSON line and optional bytes back.
enum Link {
    static let port = 27183

    /// Nothing was sent. `refused` means the other end answered and nothing listens there,
    /// unlike a phone that is away, asleep or behind a broken tunnel.
    /// `ended` means an Android phone is there but no longer has this session, as far as can be told.
    struct Unreachable: Error {
        var refused = false
        var ended = false
    }

    static func request(_ address: String, _ payload: [String: Any], timeout: Int = 60,
                        port: Int = port) throws -> ([String: Any], Data) {
        var payload = payload
        if let pin = payload.removeValue(forKey: "pin") as? String {
            let link = try SecureLink(WiFi.endpoint(address), timeout: min(5, max(4, timeout))) { $0 == pin }
            defer { link.close() }
            try link.say(payload)
            var received = Data()
            while true {
                if let reply = try parse(received) { return reply }
                guard let more = link.hear(for: timeout) else {
                    throw Failure("The phone stopped answering. Check the screen before retrying.")
                }
                received.append(more)
            }
        }
        var hints = addrinfo()
        hints.ai_socktype = SOCK_STREAM
        var found: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(address, String(port), &hints, &found) == 0, let info = found else { throw Unreachable() }
        defer { freeaddrinfo(found) }
        let descriptor = socket(info.pointee.ai_family, info.pointee.ai_socktype, info.pointee.ai_protocol)
        guard descriptor >= 0 else { throw Unreachable() }
        defer { close(descriptor) }
        var limit = timeval(tv_sec: timeout, tv_usec: 0)
        var connectLimit: Int32 = Int32(min(5, timeout))
        var on: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(descriptor, SOL_SOCKET, SO_SNDTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(descriptor, IPPROTO_TCP, TCP_CONNECTIONTIMEOUT, &connectLimit, socklen_t(MemoryLayout<Int32>.size))
        guard connect(descriptor, info.pointee.ai_addr, info.pointee.ai_addrlen) == 0 else {
            throw Unreachable(refused: errno == ECONNREFUSED)
        }

        var received = Data()
        func say(_ message: [String: Any]) throws {
            var line = try JSONSerialization.data(withJSONObject: message)
            line.append(0x0A)
            try line.withUnsafeBytes { bytes in
                var sent = 0
                while sent < bytes.count {
                    let count = send(descriptor, bytes.baseAddress! + sent, bytes.count - sent, 0)
                    guard count > 0 else { throw Unreachable() }
                    sent += count
                }
            }
        }
        var hungUp = false
        func hear() -> Bool {
            var chunk = [UInt8](repeating: 0, count: 65_536)
            let count = recv(descriptor, &chunk, chunk.count, 0)
            hungUp = count == 0
            if count > 0 { received.append(contentsOf: chunk[0..<count]) }
            return count > 0
        }

        if payload.removeValue(forKey: "handshake") != nil, let key = payload.removeValue(forKey: "token") as? String {
            let nonce = UUID().uuidString
            try say(["hello": nonce])
            // The command hasn't left yet, so a phone that isn't there is only unreachable.
            while !received.contains(0x0A) { 
                guard received.count < 4096, hear() else { throw Unreachable(ended: hungUp) }
            }
            guard let reply = try? JSONSerialization.jsonObject(with: received.prefix { $0 != 0x0A }) as? [String: Any],
                  let theirs = reply["nonce"] as? String,
                  theirs.count == 32, theirs.allSatisfy({ $0.isASCII && $0.isHexDigit }),
                  reply["proof"] as? String == Android.proof(key, "phone:\(nonce):\(theirs)")
            else { throw Unreachable(ended: true) }
            received = Data()
            let body = String(decoding: try JSONSerialization.data(withJSONObject: payload), as: UTF8.self)
            try say(["body": body, "proof": Android.proof(key, "computer:\(nonce):\(theirs):\(body)")])
        } else {
            try say(payload)
        }

        while true {
            if let reply = try parse(received) { return reply }
            // The command may have run, so this is not safe to repeat.
            guard hear() else { throw Failure("The iPhone stopped answering. Check the screen before retrying.") }
        }
    }

    /// Returns nil until the header line and every announced byte have arrived.
    static func parse(_ data: Data) throws -> ([String: Any], Data)? {
        guard let end = data.firstIndex(of: 0x0A) else { return nil }
        guard let header = try JSONSerialization.jsonObject(with: data[data.startIndex..<end]) as? [String: Any],
              let count = header["bytes"] as? Int, count >= 0, count < 50_000_000 else {
            throw Failure("Unreadable reply from the iPhone.")
        }
        let body = data[data.index(after: end)...]
        return body.count >= count ? (header, Data(body.prefix(count))) : nil
    }
}
