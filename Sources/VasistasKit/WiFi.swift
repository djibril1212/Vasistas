import CryptoKit
import Foundation
import Network

/// An Android phone on the same Wi-Fi, without a cable or adb. Everything goes through TLS: the Mac
/// recognizes the phone by its certificate, and the phone the Mac by a key they agreed on once.
public enum WiFi {
    /// Marks a phone chosen in Setup as an Android one reached this way.
    static let team = "android-wifi"
    static let port = 27184
    static let service = "_vasistas._tcp"
    /// In front of the name of a phone found on the network. Without it, an address was typed.
    static let found = "bonjour:"

    /// What stays from one session to the next. The phone's certificate is the device in `Config`.
    struct Pairing: Codable, Equatable {
        var token: String
        var address: String
        var name: String
    }

    static func endpoint(_ address: String) throws -> NWEndpoint {
        if address.hasPrefix(found) {
            return .service(name: String(address.dropFirst(found.count)), type: service, domain: "local.", interface: nil)
        }
        let parts = address.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard let host = parts.first, IPv4Address(host) != nil, parts.count <= 2,
              let port = NWEndpoint.Port(parts.count == 2 ? parts[1] : String(port)) else {
            throw Failure("“\(address)” isn't an address like 192.168.1.20.")
        }
        return .hostPort(host: NWEndpoint.Host(host), port: port)
    }

    /// The phones that are waiting for a computer or already have one, by name.
    public static func nearby(for seconds: TimeInterval = 3) -> [String] {
        let browser = NWBrowser(for: .bonjour(type: service, domain: "local."), using: .tcp)
        let lock = NSLock()
        var names: Set<String> = []
        browser.browseResultsChangedHandler = { results, _ in
            lock.withLock {
                names = Set(results.compactMap { if case let .service(name, _, _, _) = $0.endpoint { name } else { nil } })
            }
        }
        browser.start(queue: .global())
        Thread.sleep(forTimeInterval: seconds)
        browser.cancel()
        return lock.withLock { names.sorted() }
    }

    static func hash(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    /// Six digits that both ends work out from what they really exchanged. Someone in between would
    /// have exchanged something else with each of them, and can't choose it to make the digits agree.
    static func digits(certificate: String, key: String, nonce: String) -> String {
        let hash = SHA256.hash(data: Data("vasistas-pair:\(certificate):\(key):\(nonce)".utf8))
        let number = hash.prefix(6).reduce(UInt64(0)) { $0 << 8 | UInt64($1) } % 1_000_000
        return String(format: "%06d", Int(number))
    }

    /// Agrees on a key with a phone that is waiting for a computer, and chooses that phone. `confirm`
    /// shows the digits and says whether the phone shows the same ones. The phone asks the same thing.
    public static func pair(_ target: String, isAddress: Bool, store: Store = Store(),
                            confirm: (String) -> Bool) throws {
        if (try? store.config())?.team == WiFi.team {
            // The phone ends that session as soon as it waits for a computer.
            try store.withRunnerLock { if let session = store.currentSession { store.forget(session) } }
        } else if store.currentSession != nil, !store.runnerStopped {
            throw Failure("Stop Runner before choosing another phone.")
        }
        let address = isAddress ? target : found + target
        let key = try Phone.newKey()
        let link: SecureLink
        do { link = try SecureLink(endpoint(address), timeout: 10) { _ in true } } catch is Link.Unreachable {
            throw Failure("Couldn't reach the phone. In Vasistas on the phone, choose Connect over Wi-Fi, then try again.")
        }
        defer { link.close() }

        func hear(_ seconds: Int) throws -> [String: Any] {
            var received = Data()
            while true {
                if let reply = try Link.parse(received) {
                    guard reply.0["ok"] as? Bool == true else {
                        throw Failure(reply.0["error"] as? String == "refused" ? "The phone said no, or nobody answered there."
                                      : "The phone isn't waiting for a computer. In Vasistas there, choose Connect over Wi-Fi.")
                    }
                    return reply.0
                }
                guard let more = link.hear(for: seconds) else {
                    throw Failure("The phone stopped answering. Nothing was saved: start again.")
                }
                received.append(more)
            }
        }
        // The key is only promised at first, so that nobody in between can search for a matching one.
        let name = Host.current().localizedName ?? "Mac"
        try link.say(["pair": hash(Data(key.utf8)), "name": name])
        guard let nonce = try hear(10)["nonce"] as? String, nonce.count == 32 else {
            throw Failure("This phone needs a newer Vasistas.")
        }
        try link.say(["key": key])
        guard confirm(digits(certificate: link.certificate, key: key, nonce: nonce)) else {
            throw Failure("Nothing was saved. If the codes really differ, someone else may be on this network: use another one.")
        }
        try link.say(["same": true])
        _ = try hear(70)
        try store.save(Config(device: link.certificate, team: team, runner: ""))
        try store.write(Pairing(token: key, address: address, name: isAddress ? "Android" : target), "wifi.json")
    }

    /// Begins a session with the phone paired earlier.
    static func session(_ config: Config, store: Store) throws -> Session {
        guard let pairing = store.read(Pairing.self, "wifi.json") else {
            throw Failure("This phone isn't paired any more. Pair it again in Setup.")
        }
        return Session(token: pairing.token, address: pairing.address, device: config.device, team: team)
    }

    static func explain(_ error: String) -> String {
        switch error {
        case "not-paired": return "The phone no longer knows this Mac. Pair it again in Setup."
        case "pairing": return "The phone is waiting for a new computer. Finish or cancel that there."
        default: return error
        }
    }
}

/// A TLS connection, used one step at a time. `accept` judges the certificate, by its SHA-256.
final class SecureLink {
    private let connection: NWConnection
    private(set) var certificate = ""

    init(_ endpoint: NWEndpoint, timeout: Int, accept: @escaping (String) -> Bool) throws {
        let tls = NWProtocolTLS.Options()
        let queue = DispatchQueue(label: "vasistas.wifi")
        final class Seen { var certificate = "" }
        let seen = Seen()
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv13)
        // The phone signs its own certificate: no authority vouches for it, only the pairing does.
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, trust, done in
            let chain = SecTrustCopyCertificateChain(sec_trust_copy_ref(trust).takeRetainedValue()) as? [SecCertificate]
            seen.certificate = chain?.first.map { WiFi.hash(SecCertificateCopyData($0) as Data) } ?? ""
            done(!seen.certificate.isEmpty && accept(seen.certificate))
        }, queue)
        let parameters = NWParameters(tls: tls)
        (parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = .v4
        parameters.prohibitedInterfaceTypes = [.cellular]
        connection = NWConnection(to: endpoint, using: parameters)

        let settled = DispatchSemaphore(value: 0)
        final class Outcome { var error: Error? = Link.Unreachable() }
        let outcome = Outcome()
        connection.stateUpdateHandler = { [connection] state in
            switch state {
            case .ready: outcome.error = nil
            case .waiting(let error):
                if connection.currentPath?.unsatisfiedReason == .localNetworkDenied {
                    outcome.error = Failure("macOS keeps Vasistas off your network. Allow it in System Settings → Privacy & Security → Local Network.")
                } else if case .posix(.ECONNREFUSED) = error {
                    outcome.error = Link.Unreachable(refused: true)
                } else { return } // It may still turn up.
            case .failed: break
            default: return
            }
            settled.signal()
        }
        connection.start(queue: queue)
        let late = settled.wait(timeout: .now() + .seconds(timeout)) == .timedOut
        connection.stateUpdateHandler = nil
        // Read on the queue that writes them.
        let (error, name) = queue.sync { (late ? Link.Unreachable() : outcome.error, seen.certificate) }
        if let error {
            connection.cancel()
            throw error
        }
        certificate = name
    }

    func say(_ message: [String: Any]) throws {
        var line = try JSONSerialization.data(withJSONObject: message)
        line.append(0x0A)
        let sent = DispatchSemaphore(value: 0)
        final class Outcome { var error: Error? }
        let outcome = Outcome()
        connection.send(content: line, completion: .contentProcessed { outcome.error = $0; sent.signal() })
        guard sent.wait(timeout: .now() + 30) == .success, outcome.error == nil else {
            throw Failure("The phone stopped answering. Check the screen before retrying.")
        }
    }

    /// The next bytes, or nil if none come in time or none ever will.
    func hear(for seconds: Int) -> Data? {
        let heard = DispatchSemaphore(value: 0)
        final class Outcome { var data: Data? }
        let outcome = Outcome()
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { data, _, _, _ in
            outcome.data = data
            heard.signal()
        }
        guard heard.wait(timeout: .now() + .seconds(seconds)) == .success else { return nil }
        return outcome.data?.isEmpty == false ? outcome.data : nil
    }

    func close() { connection.cancel() }
}
