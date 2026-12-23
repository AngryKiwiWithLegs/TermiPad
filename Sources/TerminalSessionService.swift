// M6 remote terminal sessions (docs/m6-remote-terminal.md).
// Responsibilities: own the pseudo-terminal sessions TermiPad starts itself — the user's login shell or a tool saved in the
// library — and let any number of viewers (the Mac window, a paired phone) watch and operate the same session.
// Boundaries: never attaches to Terminal/iTerm windows the user opened; sessions and their output live in memory only and are
// never written to disk; this file knows nothing about the network (MobilePairingService is the only remote viewer).
import Foundation
import SwiftTerm

/// Byte ring buffer with absolute offsets: viewers keep a cursor and can resume after a dropped connection.
struct TerminalOutputBuffer {
    static let capacity = 256 * 1024

    private var bytes = Data()
    /// Absolute offset of the first byte still held.
    private(set) var startOffset = 0
    var endOffset: Int { startOffset + bytes.count }

    mutating func append(_ slice: ArraySlice<UInt8>) {
        bytes.append(contentsOf: slice)
        // Trim only once a quarter over the limit, so a steady stream does not move the whole buffer on every read.
        if bytes.count > Self.capacity + Self.capacity / 4 {
            let dropped = bytes.count - Self.capacity
            bytes = Data(bytes.suffix(Self.capacity))
            startOffset += dropped
        }
    }

    /// Up to `limit` bytes from `offset`. An offset that has already been dropped (or never existed) starts at the
    /// oldest byte held; the returned offset tells the viewer where the bytes really begin.
    func read(from offset: Int, limit: Int) -> (offset: Int, bytes: Data) {
        let start = (startOffset...endOffset).contains(offset) ? offset : startOffset
        let lower = bytes.startIndex + (start - startOffset)
        let upper = lower + min(limit, bytes.endIndex - lower)
        return (start, Data(bytes[lower..<upper]))
    }
}

@MainActor
final class TerminalSession: ObservableObject, Identifiable {
    struct Size: Equatable, Sendable {
        var cols: Int
        var rows: Int

        /// Sizes come from the phone, so they are clamped before they reach the pseudo-terminal.
        init(cols: Int, rows: Int) {
            self.cols = min(max(cols, 10), 500)
            self.rows = min(max(rows, 4), 300)
        }
    }

    let id = UUID()
    let title: String
    let startedAt = Date()
    @Published private(set) var isRunning = true
    /// nil while running, and also when the process was ended by a signal.
    @Published private(set) var exitCode: Int?
    @Published private(set) var size: Size

    private(set) var output = TerminalOutputBuffer()
    private var viewers: [UUID: @MainActor () -> Void] = [:]
    private let process = PseudoTerminalProcess()
    private let replies = ReplyBridge()
    /// Hidden emulator that answers the queries programs send to a terminal (cursor position, device attributes…).
    /// Exactly one party may answer: if each viewer did, a program would receive every answer several times, and
    /// replaying old output to a new viewer would type stale answers into the shell.
    private let responder: Terminal

    fileprivate init(title: String, size: Size) {
        self.title = title
        self.size = size
        responder = Terminal(
            delegate: replies, options: TerminalOptions(cols: size.cols, rows: size.rows, scrollback: 0))
        replies.onReply = { [weak self] in self?.process.write($0) }
        process.onOutput = { [weak self] slice in
            guard let self else { return }
            output.append(slice)
            responder.feed(buffer: slice)
            notifyViewers()
        }
        process.onExit = { [weak self] code in
            guard let self else { return }
            exitCode = code
            isRunning = false
            notifyViewers()
            TerminalSessionService.shared.sessionDidEnd(self)
        }
    }

    fileprivate func start(executable: String, arguments: [String], environment: [String], directory: String) -> Bool {
        process.start(
            executable: executable, arguments: arguments, environment: environment,
            directory: directory, cols: size.cols, rows: size.rows)
    }

    // MARK: - Viewers

    /// `onChange` runs on the main thread whenever there is new output, a new size, or the session ended.
    /// Viewers then read what they need at their own pace, so a slow phone never holds the session up.
    func addViewer(_ id: UUID, onChange: @escaping @MainActor () -> Void) {
        viewers[id] = onChange
    }

    func removeViewer(_ id: UUID) {
        viewers.removeValue(forKey: id)
    }

    private func notifyViewers() {
        for onChange in viewers.values { onChange() }
    }

    // MARK: - Operation

    func send(_ data: Data) {
        guard isRunning, !data.isEmpty else { return }
        process.write(data)
    }

    /// The size belongs to whoever used the session last; the other viewers follow it.
    func resize(cols: Int, rows: Int) {
        let newSize = Size(cols: cols, rows: rows)
        guard isRunning, newSize != size else { return }
        size = newSize
        responder.resize(cols: newSize.cols, rows: newSize.rows)
        process.resize(cols: newSize.cols, rows: newSize.rows)
        notifyViewers()
    }

    func close() {
        guard isRunning else { return }
        process.hangUp()
    }
}

/// SwiftTerm's delegate is not actor-isolated. The responder is only ever fed on the main thread and answers
/// synchronously, so this bridge just states that.
private final class ReplyBridge: TerminalDelegate {
    var onReply: @MainActor (Data) -> Void = { _ in }

    func send(source: Terminal, data: ArraySlice<UInt8>) {
        let reply = Data(data)
        MainActor.assumeIsolated { onReply(reply) }
    }
}

@MainActor
final class TerminalSessionService: ObservableObject {
    static let shared = TerminalSessionService()

    static let maximumRunningSessions = 8
    /// Ended sessions stay readable until this many newer ones have ended.
    static let maximumEndedSessions = 5

    enum StartError: Error, Equatable {
        case tooManySessions
        case launchFailed

        var message: String {
            switch self {
            case .tooManySessions: return "Too many terminals are running on the Mac. End one and try again."
            case .launchFailed: return "The Mac could not start the terminal."
            }
        }
    }

    @Published private(set) var sessions: [TerminalSession] = []

    func session(id: UUID?) -> TerminalSession? {
        sessions.first { $0.id == id }
    }

    /// The user's login shell in the home folder.
    func openShell(cols: Int = 80, rows: Int = 24) throws -> TerminalSession {
        let shell = Self.loginShell
        let name = (shell as NSString).lastPathComponent
        // A leading "-" in argv[0] is how a terminal asks for a login shell.
        return try start(title: name, executable: shell, arguments: ["-\(name)"], cols: cols, rows: rows)
    }

    /// A command saved on this Mac. Login + interactive so it sees the same PATH as in a terminal window.
    func openCommand(_ command: String, title: String, cols: Int = 80, rows: Int = 24) throws -> TerminalSession {
        try start(
            title: title, executable: Self.loginShell, arguments: [Self.loginShell, "-l", "-i", "-c", command],
            cols: cols, rows: rows)
    }

    /// `arguments` includes argv[0].
    func start(
        title: String, executable: String, arguments: [String], cols: Int, rows: Int
    ) throws -> TerminalSession {
        guard sessions.filter(\.isRunning).count < Self.maximumRunningSessions else {
            throw StartError.tooManySessions
        }
        let session = TerminalSession(title: title, size: .init(cols: cols, rows: rows))
        guard session.start(
            executable: executable, arguments: arguments,
            environment: Self.environment, directory: NSHomeDirectory()) else {
            throw StartError.launchFailed
        }
        sessions.append(session)
        return session
    }

    /// Ends a running session, or removes an ended one from the list.
    func close(_ session: TerminalSession) {
        if session.isRunning {
            session.close()
        } else {
            sessions.removeAll { $0.id == session.id }
        }
    }

    fileprivate func sessionDidEnd(_ session: TerminalSession) {
        let ended = sessions.filter { !$0.isRunning }
        let surplus = Set(ended.dropLast(Self.maximumEndedSessions).map(\.id))
        sessions.removeAll { surplus.contains($0.id) }
        objectWillChange.send()
    }

    // MARK: - Launch parameters

    private static var loginShell: String {
        if let entry = getpwuid(getuid()), let shell = entry.pointee.pw_shell {
            let path = String(cString: shell)
            if path.hasPrefix("/"), FileManager.default.isExecutableFile(atPath: path) { return path }
        }
        return "/bin/zsh"
    }

    private static var environment: [String] {
        var values = Terminal.getEnvironmentVariables(termName: "xterm-256color")
        values.append("PATH=/usr/bin:/bin:/usr/sbin:/sbin")
        values.append("SHELL=\(loginShell)")
        values.append("TERM_PROGRAM=TermiPad")
        for name in ["TMPDIR", "SSH_AUTH_SOCK", "ZDOTDIR"] {
            if let value = ProcessInfo.processInfo.environment[name] { values.append("\(name)=\(value)") }
        }
        return values
    }
}
