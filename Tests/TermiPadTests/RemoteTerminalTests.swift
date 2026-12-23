import CryptoKit
import SwiftUI
import Network
import XCTest
@testable import TermiPad

/// M6 remote terminal (docs/m6-remote-terminal.md): real pseudo-terminal sessions, and the phone protocol over a
/// real loopback connection with an in-memory key store.
@MainActor
final class RemoteTerminalTests: XCTestCase {
    private let service = TerminalSessionService.shared
    private var originalDenialReason: (@MainActor () -> String?)!
    /// Sessions an earlier test failed to end; that failure must not spread to every test after it.
    private var leftovers: Set<UUID> = []
    private let shellFolder = FileManager.default.temporaryDirectory.appendingPathComponent("termipad-\(UUID())")

    override func setUp() async throws {
        leftovers = Set(service.sessions.map(\.id))
        originalDenialReason = MobilePairingService.terminalDenialReason
        // The Mac running the tests may be locked; the gate itself is tested separately.
        MobilePairingService.terminalDenialReason = { nil }
        // Real shells run here; their commands must not end up in the history of whoever runs the tests.
        try FileManager.default.createDirectory(at: shellFolder, withIntermediateDirectories: true)
        setenv("ZDOTDIR", shellFolder.path, 1)
    }

    override func tearDown() async throws {
        MobilePairingService.terminalDenialReason = originalDenialReason
        RemoteTerminalViewer.disconnectAll(reason: "test ended")
        let sessions = service.sessions.filter { !leftovers.contains($0.id) }
        for session in sessions { session.close() }
        try await waitUntil("sessions end") { sessions.allSatisfy { !$0.isRunning } }
        for session in sessions { service.close(session) }
        unsetenv("ZDOTDIR")
        try FileManager.default.removeItem(at: shellFolder)
    }

    private func waitUntil(
        _ what: String, timeout: TimeInterval = 8, _ condition: @MainActor () -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < deadline else { return XCTFail("Timed out waiting: \(what)") }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    private func start(_ arguments: String..., cols: Int = 80, rows: Int = 24) throws -> TerminalSession {
        try service.start(title: "test", executable: arguments[0], arguments: arguments, cols: cols, rows: rows)
    }

    private func text(_ session: TerminalSession) -> String {
        String(decoding: session.output.read(from: 0, limit: .max).bytes, as: UTF8.self)
    }

    // MARK: - Output buffer

    func testBufferResumesAtOffsetAndReportsDroppedOutput() {
        var buffer = TerminalOutputBuffer()
        buffer.append(Array("hello world".utf8)[...])
        XCTAssertEqual(buffer.read(from: 6, limit: 100).bytes, Data("world".utf8))
        XCTAssertEqual(buffer.read(from: 0, limit: 5).bytes, Data("hello".utf8))
        XCTAssertEqual(buffer.read(from: 6, limit: .max).bytes, Data("world".utf8), "No limit, not from the start")

        for _ in 0..<10 { buffer.append([UInt8](repeating: 65, count: 64 * 1024)[...]) }
        XCTAssertEqual(buffer.endOffset, 11 + 640 * 1024)
        XCTAssertGreaterThan(buffer.startOffset, 0)
        XCTAssertEqual(buffer.read(from: 0, limit: 10).offset, buffer.startOffset)
        XCTAssertTrue(buffer.read(from: buffer.endOffset, limit: 10).bytes.isEmpty)
        XCTAssertEqual(buffer.read(from: buffer.endOffset + 999, limit: 10).offset, buffer.startOffset)
    }

    // MARK: - Sessions

    func testOutputAndExitCode() async throws {
        let session = try start("/bin/sh", "-c", "echo out; exit 3")
        try await waitUntil("exit") { !session.isRunning }
        XCTAssertEqual(text(session), "out\r\n")
        XCTAssertEqual(session.exitCode, 3)
    }

    func testLastOutputBeforeExitIsNotLost() async throws {
        let session = try start("/bin/sh", "-c", "seq 1 20000; echo THE-END")
        try await waitUntil("exit") { !session.isRunning }
        XCTAssertTrue(text(session).hasSuffix("THE-END\r\n"))
    }

    func testInputReachesProgramAndLargeInputIsComplete() async throws {
        let session = try start("/bin/sh", "-c", "stty raw -echo; echo ready; head -c 100000 | wc -c")
        try await waitUntil("ready") { self.text(session).contains("ready") }
        session.send(Data(repeating: 120, count: 100_000))
        try await waitUntil("exit") { !session.isRunning }
        XCTAssertTrue(text(session).contains("100000"), text(session))
    }

    func testResizeReachesProgramAndIsClamped() async throws {
        let session = try start("/bin/sh", "-c", "stty size; trap 'stty size' WINCH; while :; do sleep 0.05; done",
                                cols: 100, rows: 30)
        try await waitUntil("initial size") { self.text(session).contains("30 100") }
        session.resize(cols: 52, rows: 41)
        try await waitUntil("new size") { self.text(session).contains("41 52") }
        session.resize(cols: 1, rows: 100_000)
        XCTAssertEqual(session.size, .init(cols: 10, rows: 300))
    }

    func testControlCInterruptsForegroundProgram() async throws {
        let session = try service.openShell()
        // "ready" comes from the foreground program itself: a Control-C sent while the shell is still handing the
        // terminal over would reach only the shell.
        session.send(Data("sh -c \"echo re''ady; exec sleep 100\"\r".utf8))
        try await waitUntil("command started") { self.text(session).contains("ready\r\n") }
        session.send(Data([3]))
        session.send(Data("echo sur''vived\r".utf8))
        try await waitUntil("shell is back") { self.text(session).contains("survived") }
        XCTAssertTrue(session.isRunning)
    }

    func testCloseEndsProgramThatIgnoresHangUp() async throws {
        let session = try start("/bin/sh", "-c", "trap '' HUP TERM; echo ready; while :; do sleep 0.05; done")
        try await waitUntil("ready") { self.text(session).contains("ready") }
        session.close()
        try await waitUntil("forced end") { !session.isRunning }
        XCTAssertNil(session.exitCode, "Ended by a signal has no exit code")
    }

    /// macOS may report an exit a few milliseconds before the program can be reaped. Trying only once left the
    /// terminal "running" for good.
    func testExitIsNoticedWhenTheProgramCannotBeReapedYet() async throws {
        let process = PseudoTerminalProcess()
        var refusals = 5
        process.reap = { pid, status in
            refusals -= 1
            return refusals >= 0 ? 0 : waitpid(pid, status, WNOHANG)
        }
        var exits: [Int?] = []
        process.onExit = { exits.append($0) }
        XCTAssertTrue(process.start(
            executable: "/bin/sh", arguments: ["/bin/sh", "-c", "exit 3"], environment: [], directory: "/",
            cols: 80, rows: 24))
        try await waitUntil("exit") { !exits.isEmpty }
        XCTAssertEqual(exits, [3])
    }

    func testTerminalQueryIsAnsweredOnceOnTheMac() async throws {
        let session = try start(
            "/bin/sh", "-c", #"stty raw -echo; printf '\033[6n'; head -c 6 | od -An -c; stty sane"#)
        // Two viewers must not lead to two answers; they are passive here.
        session.addViewer(UUID()) {}
        session.addViewer(UUID()) {}
        try await waitUntil("exit") { !session.isRunning }
        XCTAssertTrue(text(session).contains("033   [   1   ;   1   R"), text(session))
    }

    func testChildDoesNotInheritAppDescriptors() async throws {
        let session = try start("/bin/sh", "-c", "ls /dev/fd | tr '\\n' ' '")
        try await waitUntil("exit") { !session.isRunning }
        let descriptors = text(session).split(whereSeparator: \.isWhitespace).compactMap { Int($0) }
        XCTAssertLessThanOrEqual(descriptors.max() ?? 0, 4, text(session))
    }

    func testRunningSessionLimit() throws {
        for _ in 0..<TerminalSessionService.maximumRunningSessions { _ = try start("/bin/cat") }
        XCTAssertThrowsError(try start("/bin/cat")) {
            XCTAssertEqual($0 as? TerminalSessionService.StartError, .tooManySessions)
        }
    }

    // MARK: - Mac page

    /// The page shows a running session and typing into it reaches the program.
    func testMacPageShowsSessionAndAcceptsTyping() async throws {
        let session = try start("/bin/sh")
        let host = NSHostingView(rootView: RemoteTerminalView(language: .english).frame(width: 900, height: 520))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 520), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.contentView = nil }
        func terminalView(in view: NSView) -> ViewerTerminalView? {
            (view as? ViewerTerminalView) ?? view.subviews.lazy.compactMap { terminalView(in: $0) }.first
        }
        try await waitUntil("terminal appears") { host.layoutSubtreeIfNeeded(); return terminalView(in: host) != nil }
        let view = try XCTUnwrap(terminalView(in: host))
        // Shown first, so that the view has to continue from an offset when the rest arrives.
        try await waitUntil("prompt on screen") {
            view.getTerminal().getLine(row: 0)?.translateToString().contains("$") == true
        }
        view.insertText("echo typed-$((40+2))", replacementRange: NSRange(location: NSNotFound, length: 0))
        view.insertText("\r", replacementRange: NSRange(location: NSNotFound, length: 0))
        try await waitUntil("typed command ran") { self.text(session).contains("typed-42\r\n") }
        try await waitUntil("screen shows it") {
            let terminal = view.getTerminal()
            return (0..<terminal.rows).contains { terminal.getLine(row: $0)?.translateToString().hasPrefix("typed-42") == true }
        }
        XCTAssertEqual(session.size, .init(cols: view.getTerminal().cols, rows: view.getTerminal().rows))
        if let path = ProcessInfo.processInfo.environment["TERMIPAD_PAGE_IMAGE"],
           let image = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: image)
            try image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
    }

    // MARK: - Gate

    func testTerminalsNeedTheRemoteWindow() {
        RemoteAllowWindow.shared.close()
        XCTAssertNotNil(originalDenialReason())
    }

    func testWindowStaysOpenWhileLockedUnlessTurnedOff() {
        let window = RemoteAllowWindow()
        window.open(authenticated: true)
        window.invalidateOnLock()
        XCTAssertTrue(window.isOpen)
        window.close()
        XCTAssertFalse(window.staysOpenWhileLocked)
        window.open(authenticated: true, staysOpenWhileLocked: false)
        window.invalidateOnLock()
        XCTAssertFalse(window.isOpen, "Turned off: locking closes the window")
    }

    // MARK: - Phone protocol over loopback

    func testPhoneOpensOperatesResumesAndSeesExit() async throws {
        let mac = try LoopbackMac()
        defer { mac.stop() }

        let opened = try await mac.phone().request(.openTerminal) { $0.terminalCols = 60; $0.terminalRows = 20 }
        let id = try XCTUnwrap(opened.terminalID)
        let listed = try await mac.phone().request(.listTerminals)
        XCTAssertEqual(listed.terminals?.map(\.id), [id])

        let first = try await mac.phone()
        let attached = try await first.request(.attachTerminal) { $0.terminalID = id }
        XCTAssertEqual(attached.status, .accepted)
        try first.send(.terminalInput) { $0.terminalInput = Data("echo one-$((40+2)); stty size\r".utf8) }
        try await first.readUntil("one-42")
        try await first.readUntil("20 60")
        first.close()

        // Output produced while the phone is away arrives after reconnecting, starting exactly where it left off.
        let session = try XCTUnwrap(service.session(id: id))
        session.send(Data("echo two-$((40+3))\r".utf8))
        try await waitUntil("output while away") { self.text(session).contains("two-43") }
        let second = try await mac.phone()
        _ = try await second.request(.attachTerminal) { $0.terminalID = id; $0.streamResumeOffset = first.offset }
        try await second.readUntil("two-43")
        XCTAssertFalse(second.text.contains("one-42"), "Already received output must not be sent again")
        XCTAssertEqual(second.firstOffset, first.offset)

        try second.send(.terminalResize) { $0.terminalCols = 44; $0.terminalRows = 33 }
        try second.send(.terminalInput) { $0.terminalInput = Data("stty size; exit 7\r".utf8) }
        try await second.readUntil("33 44")
        let end = try await second.readUntilFrame(.ended)
        XCTAssertEqual(end.exitCode, 7)
        second.close()
    }

    func testFloodReachesPhoneCompletely() async throws {
        let mac = try LoopbackMac()
        defer { mac.stop() }
        let session = try start("/bin/sh", "-c", "read x; seq 1 30000; echo THE-END")
        let phone = try await mac.phone()
        _ = try await phone.request(.attachTerminal) { $0.terminalID = session.id }
        try phone.send(.terminalInput) { $0.terminalInput = Data("\r".utf8) }
        try await phone.readUntil("THE-END")
        XCTAssertEqual(phone.offset, session.output.endOffset)
        phone.close()
    }

    func testRevokingDeviceCutsOnlyItsTerminal() async throws {
        let mac = try LoopbackMac()
        defer { mac.stop() }
        let session = try start("/bin/cat")
        let phone = try await mac.phone()
        _ = try await phone.request(.attachTerminal) { $0.terminalID = session.id }
        RemoteTerminalViewer.disconnectAll(deviceID: UUID(), reason: "other device")
        try phone.send(.terminalInput) { $0.terminalInput = Data("still-here\r".utf8) }
        try await phone.readUntil("still-here")
        RemoteTerminalViewer.disconnectAll(deviceID: mac.deviceID, reason: "revoked")
        let frame = try await phone.readUntilFrame(.disconnected)
        XCTAssertEqual(frame.reason, "revoked")
        XCTAssertTrue(session.isRunning, "Cutting the phone off must not kill the program")
        phone.close()
    }

    func testClosedWindowRejectsAndCutsAttachedPhone() async throws {
        let mac = try LoopbackMac()
        defer { mac.stop() }
        let session = try start("/bin/cat")
        let phone = try await mac.phone()
        _ = try await phone.request(.attachTerminal) { $0.terminalID = session.id }
        MobilePairingService.terminalDenialReason = { "closed" }
        try phone.send(.terminalInput) { $0.terminalInput = Data("must-not-arrive\r".utf8) }
        _ = try await phone.readUntilFrame(.disconnected)
        XCTAssertFalse(text(session).contains("must-not-arrive"))
        let rejected = try await mac.phone().request(.openTerminal)
        XCTAssertEqual(rejected.status, .rejected)
        XCTAssertEqual(rejected.reason, "closed")
        phone.close()
    }

    /// Not a check: serves this Mac's terminals to the companion app in the iOS Simulator, with a throwaway pairing.
    /// TERMIPAD_SERVE_SECONDS=300 TERMIPAD_SERVE_PAIRING=<file> swift test --filter testServeForSimulator
    func testServeForSimulator() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let seconds = environment["TERMIPAD_SERVE_SECONDS"].flatMap(Double.init),
              let path = environment["TERMIPAD_SERVE_PAIRING"] else {
            throw XCTSkip("Development helper")
        }
        let mac = try LoopbackMac()
        defer { mac.stop() }
        let port = try await mac.port()
        let pairing = TestPairing(
            identity: mac.phoneIdentity.privateKeyData,
            credentials: CompanionPairingCredentials(
                deviceID: mac.deviceID, macPublicKey: try mac.macIdentity.publicKeyData(),
                macFingerprint: MobilePairingCrypto.fingerprint(forPublicKeyData: try mac.macIdentity.publicKeyData()),
                deviceName: "Simulator", tailnetEndpoint: "127.0.0.1:\(port)"))
        // The phone takes over the address of every handshake; without one it forgets how to come back here.
        TailnetTunnelService.endpointHolder.set(pairing.credentials.tailnetEndpoint)
        defer { TailnetTunnelService.endpointHolder.set(nil) }
        try JSONEncoder().encode(pairing).base64EncodedString().write(toFile: path, atomically: true, encoding: .utf8)
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    private struct TestPairing: Codable {
        let identity: Data
        let credentials: CompanionPairingCredentials
    }
}

// MARK: - Loopback helpers

private final class MemoryStore: MobileSecureKeyValueStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: String] = [:]

    func save(_ value: String, for account: String) throws { lock.withLock { values[account] = value } }
    func string(for account: String) throws -> String? { lock.withLock { values[account] } }
    func remove(account: String) throws { _ = lock.withLock { values.removeValue(forKey: account) } }
}

/// The Mac's real tunnel handshake on a loopback port, with one paired phone.
private final class LoopbackMac: @unchecked Sendable {
    let phoneIdentity = MobilePairingIdentity.generate()
    let macIdentity: MobilePairingIdentity
    let deviceID: UUID
    private let listener: NWListener
    private let queue = DispatchQueue(label: "loopback-mac")

    init() throws {
        let store = MemoryStore()
        macIdentity = try PairedDeviceStore.MobilePairingIdentityStore.loadOrCreate(store: store)
        deviceID = try PairedDeviceStore.add(
            displayName: "Test phone", publicKeyData: phoneIdentity.publicKeyData(), store: store).id
        let parameters = MobilePairingService.lowLatencyTCP()
        parameters.requiredInterfaceType = .loopback
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [queue] in
            MobilePairingService.beginResumeOnlyHandshake(on: $0, queue: queue, store: store)
        }
        listener.start(queue: queue)
    }

    func stop() { listener.cancel() }

    func port() async throws -> UInt16 {
        for _ in 0..<500 {
            if listener.state == .ready, let port = listener.port, port.rawValue != 0 { return port.rawValue }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        throw XCTestError(.timeoutWhileWaiting)
    }

    func phone() async throws -> TestPhone {
        try await TestPhone(port: port(), identity: phoneIdentity, deviceID: deviceID, mac: macIdentity)
    }
}

private final class TestPhone: @unchecked Sendable {
    private let connection: NWConnection
    private var buffer = Data()
    private var key: SymmetricKey!
    private(set) var output = Data()
    private(set) var offset = 0
    private(set) var firstOffset: Int?
    var text: String { String(decoding: output, as: UTF8.self) }

    init(port: UInt16, identity: MobilePairingIdentity, deviceID: UUID, mac: MobilePairingIdentity) async throws {
        connection = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
        connection.start(queue: DispatchQueue(label: "test-phone"))
        _ = try await receive()
        let nonce = MobilePairingCrypto.generateNonce()
        let hello = MobilePairingHandshake.PhoneResumeHello(
            protocolVersion: MobilePairingHandshake.currentProtocolVersion, deviceID: deviceID,
            phonePublicKey: try identity.publicKeyData(), phoneNonce: nonce)
        connection.send(
            content: MobilePairingFrame.encode(try JSONEncoder().encode(hello)), completion: .contentProcessed { _ in })
        let resumed = try JSONDecoder().decode(MobilePairingHandshake.MacResumeHello.self, from: await receive())
        key = try identity.resumeSessionKey(
            peerPublicKeyData: mac.publicKeyData(), macNonce: resumed.macNonce, phoneNonce: nonce)
    }

    func close() { connection.cancel() }

    func send(_ operation: PairedDeviceOperation, _ fill: (inout MobilePairingRequest) -> Void = { _ in }) throws {
        var request = MobilePairingRequest(operation: operation, requestID: UUID(), toolID: nil)
        fill(&request)
        connection.send(
            content: MobilePairingFrame.encode(try MobilePairingEnvelope.seal(request, using: key)),
            completion: .contentProcessed { _ in })
    }

    func request(
        _ operation: PairedDeviceOperation, _ fill: (inout MobilePairingRequest) -> Void = { _ in }
    ) async throws -> MobileTerminalResponse {
        try send(operation, fill)
        return try JSONDecoder().decode(
            MobileTerminalResponse.self, from: MobilePairingCrypto.open(await receive(), using: key))
    }

    func readUntil(_ marker: String) async throws {
        while !text.contains(marker) { _ = try await nextFrame() }
    }

    func readUntilFrame(_ kind: MobileTerminalFrame.Kind) async throws -> MobileTerminalFrame {
        while true {
            let frame = try await nextFrame()
            if frame.kind == kind { return frame }
        }
    }

    private func nextFrame() async throws -> MobileTerminalFrame {
        let frame = try JSONDecoder().decode(
            MobileTerminalFrame.self, from: MobilePairingCrypto.open(await receive(), using: key))
        if frame.kind == .output, let start = frame.offset, let bytes = frame.bytes {
            firstOffset = firstOffset ?? start
            output += bytes
            offset = start + bytes.count
        }
        return frame
    }

    private func receive() async throws -> Data {
        let deadline = DispatchWorkItem { [connection] in connection.cancel() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 10, execute: deadline)
        defer { deadline.cancel() }
        while true {
            if case .message(let message, let remainder) = MobilePairingFrame.decodeOne(from: buffer) {
                buffer = remainder
                return message
            }
            buffer += try await withCheckedThrowingContinuation { (result: CheckedContinuation<Data, Error>) in
                connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { content, _, _, error in
                    if let content { result.resume(returning: content) } else {
                        result.resume(throwing: error ?? NWError.posix(.ECONNRESET))
                    }
                }
            }
        }
    }
}
