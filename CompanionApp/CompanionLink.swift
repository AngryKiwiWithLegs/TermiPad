// M6 remote terminal (docs/m6-remote-terminal.md): an encrypted connection to the paired Mac that can stay open.
// Separate from CompanionPairingClient on purpose: that client keeps one session key for "one connection, one request",
// and any other request it makes would replace the key a running terminal needs.
import CryptoKit
import Foundation
import Network

enum CompanionLinkError: LocalizedError {
    case notPaired
    case macNotFound
    case wrongMac
    case closed
    case rejected(String)

    var errorDescription: String? {
        switch self {
        case .notPaired: return localized("Pair this iPhone with your Mac first (Tool Catalog).")
        case .macNotFound:
            return localized("Your Mac cannot be reached. Make sure it is awake and TermiPad is running. Away from home, Remote Access must be on and Tailscale online on both devices.")
        case .wrongMac: return localized("The Mac that answered is not the one you paired with.")
        case .closed: return localized("The Mac closed the connection. Its TermiPad may be too old for terminals, or this iPhone's pairing expired or was revoked.")
        case .rejected(let reason): return localized(reason)
        }
    }
}

final class CompanionLink: @unchecked Sendable {
    private static let queue = DispatchQueue(label: "com.termipad.companion.link", qos: .userInitiated)

    private let connection: NWConnection
    /// Only touched by the single reader.
    private var buffer = Data()
    private var key: SymmetricKey?

    private init(connection: NWConnection) { self.connection = connection }

    deinit { connection.cancel() }

    func cancel() { connection.cancel() }

    // MARK: - Opening

    /// Same Wi-Fi first, then the tailnet address the Mac handed out earlier.
    static func open() async throws -> CompanionLink {
        guard let credentials = CompanionPairingStore.loadCredentials(),
              let identity = CompanionPairingStore.loadIdentity() else { throw CompanionLinkError.notPaired }
        var lastError: Error = CompanionLinkError.macNotFound
        if let address = await LANBrowser.findMac(timeout: 2.5) {
            do {
                return try await open(
                    address: address, wifiOnly: true, timeout: 4, credentials: credentials, identity: identity)
            } catch { lastError = error }
        }
        try Task.checkCancellation()
        if let address = credentials.tailnetEndpoint, !address.isEmpty {
            do {
                return try await open(
                    address: address, wifiOnly: false, timeout: 10, credentials: credentials, identity: identity)
            } catch { lastError = error }
        }
        throw lastError
    }

    private static func open(
        address: String, wifiOnly: Bool, timeout: TimeInterval,
        credentials: CompanionPairingCredentials, identity: MobilePairingIdentity
    ) async throws -> CompanionLink {
        guard let separator = address.lastIndex(of: ":"),
              let port = NWEndpoint.Port(String(address[address.index(after: separator)...])) else {
            throw CompanionLinkError.macNotFound
        }
        let options = NWProtocolTCP.Options()
        options.noDelay = true
        // Notice a silently dead connection (phone changed networks) within about half a minute.
        options.enableKeepalive = true
        options.keepaliveIdle = 10
        options.keepaliveInterval = 5
        options.keepaliveCount = 3
        let parameters = NWParameters(tls: nil, tcp: options)
        if wifiOnly { parameters.requiredInterfaceType = .wifi }
        let link = CompanionLink(connection: NWConnection(
            host: NWEndpoint.Host(String(address[..<separator])), port: port, using: parameters))
        // Covers connecting and the whole handshake; cancelling makes every pending step fail.
        let deadline = DispatchWorkItem { link.cancel() }
        queue.asyncAfter(deadline: .now() + timeout, execute: deadline)
        defer { deadline.cancel() }
        try await withTaskCancellationHandler {
            try await link.connect()
            try await link.resume(credentials: credentials, identity: identity)
        } onCancel: {
            link.cancel()
        }
        return link
    }

    private func connect() async throws {
        try await withCheckedThrowingContinuation { (result: CheckedContinuation<Void, Error>) in
            var hasAnswered = false
            connection.stateUpdateHandler = { state in
                guard !hasAnswered else { return }
                switch state {
                case .ready:
                    hasAnswered = true
                    result.resume()
                case .failed, .cancelled:
                    hasAnswered = true
                    result.resume(throwing: CompanionLinkError.macNotFound)
                default:
                    break
                }
            }
            connection.start(queue: Self.queue)
        }
    }

    /// The resume handshake (docs/m0-m1-mobile-entry-design.md §3.3.1).
    private func resume(credentials: CompanionPairingCredentials, identity: MobilePairingIdentity) async throws {
        let hello = try JSONDecoder().decode(MobilePairingHandshake.MacHello.self, from: await receiveMessage())
        guard hello.protocolVersion == MobilePairingHandshake.currentProtocolVersion,
              hello.macPublicKey == credentials.macPublicKey else { throw CompanionLinkError.wrongMac }
        let nonce = MobilePairingCrypto.generateNonce()
        sendMessage(try JSONEncoder().encode(MobilePairingHandshake.PhoneResumeHello(
            protocolVersion: MobilePairingHandshake.currentProtocolVersion,
            deviceID: credentials.deviceID, phonePublicKey: try identity.publicKeyData(), phoneNonce: nonce)))
        let resumed = try JSONDecoder().decode(
            MobilePairingHandshake.MacResumeHello.self, from: await receiveMessage())
        guard resumed.macPublicKey == credentials.macPublicKey else { throw CompanionLinkError.wrongMac }
        // The key comes from the stored Mac key, so only the paired Mac can read or answer what follows.
        key = try identity.resumeSessionKey(
            peerPublicKeyData: credentials.macPublicKey, macNonce: resumed.macNonce, phoneNonce: nonce)
        if resumed.tailnetEndpoint != credentials.tailnetEndpoint {
            var updated = credentials
            updated.tailnetEndpoint = resumed.tailnetEndpoint
            try? CompanionPairingStore.save(identity: identity, credentials: updated)
        }
    }

    // MARK: - Messages

    /// Queued in call order, so keystrokes cannot overtake each other.
    func send(_ request: MobilePairingRequest) {
        guard let key, let sealed = try? MobilePairingEnvelope.seal(request, using: key) else { return }
        sendMessage(sealed)
    }

    func receive<Message: Decodable>(_ type: Message.Type) async throws -> Message {
        guard let key else { throw CompanionLinkError.closed }
        return try JSONDecoder().decode(type, from: MobilePairingCrypto.open(await receiveMessage(), using: key))
    }

    private func sendMessage(_ message: Data) {
        connection.send(
            content: MobilePairingFrame.encode(message),
            completion: .contentProcessed { [connection] error in if error != nil { connection.cancel() } })
    }

    private func receiveMessage() async throws -> Data {
        while true {
            switch MobilePairingFrame.decodeOne(from: buffer) {
            case .message(let message, let remainder):
                buffer = remainder
                return message
            case .invalid:
                throw CompanionLinkError.closed
            case .incomplete:
                buffer += try await withCheckedThrowingContinuation { (result: CheckedContinuation<Data, Error>) in
                    connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { content, _, _, _ in
                        if let content, !content.isEmpty {
                            result.resume(returning: content)
                        } else {
                            result.resume(throwing: CompanionLinkError.closed)
                        }
                    }
                }
            }
        }
    }

    /// One connection, one request, one answer.
    static func request(_ request: MobilePairingRequest) async throws -> MobileTerminalResponse {
        let link = try await open()
        defer { link.cancel() }
        link.send(request)
        let deadline = DispatchWorkItem { link.cancel() }
        queue.asyncAfter(deadline: .now() + 10, execute: deadline)
        defer { deadline.cancel() }
        let response = try await link.receive(MobileTerminalResponse.self)
        guard response.status == .accepted else {
            throw CompanionLinkError.rejected(response.reason ?? "The Mac rejected the request.")
        }
        return response
    }
}

/// Finds the Mac's address on this Wi-Fi from its Bonjour name (the address is part of the name; see CompanionPairingClient).
private enum LANBrowser {
    static func findMac(timeout: TimeInterval) async -> String? {
        let queue = DispatchQueue(label: "com.termipad.companion.link.browse")
        let browser = NWBrowser(
            for: .bonjour(type: MobilePairingCrypto.bonjourServiceType, domain: nil), using: .tcp)
        defer { browser.cancel() }
        return await withCheckedContinuation { result in
            var hasAnswered = false
            func answer(_ address: String?) {
                guard !hasAnswered else { return }
                hasAnswered = true
                result.resume(returning: address)
            }
            browser.browseResultsChangedHandler = { results, _ in
                for case .service(let name, _, _, _) in results.map(\.endpoint) {
                    if let address = CompanionPairingClient.directAddress(fromServiceName: name) {
                        return answer(address)
                    }
                }
            }
            browser.stateUpdateHandler = { if case .failed = $0 { answer(nil) } }
            browser.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) { answer(nil) }
        }
    }
}
