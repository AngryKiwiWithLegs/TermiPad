// M6 remote terminal (docs/m6-remote-terminal.md): phone-side state for the terminal list and for one open terminal.
import Foundation

@MainActor
final class RemoteTerminalList: ObservableObject {
    @Published private(set) var terminals: [MobileTerminalSummary] = []
    @Published private(set) var isBusy = false
    @Published private(set) var errorMessage: String?

    func refresh() async {
        await perform {
            let response = try await CompanionLink.request(Self.makeRequest(.listTerminals))
            self.terminals = (response.terminals ?? []).sorted { $0.startedAt > $1.startedAt }
        }
    }

    /// Starts the Mac's login shell and returns its ID.
    func openShell(cols: Int) async -> UUID? {
        var opened: UUID?
        await perform {
            var request = Self.makeRequest(.openTerminal)
            request.terminalCols = cols
            opened = try await CompanionLink.request(request).terminalID
        }
        return opened
    }

    /// Ends a running terminal, or removes an ended one from the Mac's list.
    func close(_ id: UUID) async {
        await perform {
            var request = Self.makeRequest(.closeTerminal)
            request.terminalID = id
            _ = try await CompanionLink.request(request)
        }
        await refresh()
    }

    private func perform(_ work: @MainActor () async throws -> Void) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            try await work()
            errorMessage = nil
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    nonisolated static func makeRequest(_ operation: PairedDeviceOperation) -> MobilePairingRequest {
        MobilePairingRequest(operation: operation, requestID: UUID(), toolID: nil)
    }
}

/// Keeps one terminal attached: reconnects after a drop and continues at the exact byte where it stopped.
@MainActor
final class RemoteTerminalSession: ObservableObject {
    enum State: Equatable {
        case connecting
        case live
        case reconnecting(String)
        /// nil = ended by a signal.
        case ended(exitCode: Int?)
        /// The Mac said no; only the user can decide to try again.
        case stopped(String)
    }

    @Published private(set) var state: State = .connecting

    let terminalID: UUID
    /// Screen callbacks, set by the terminal view.
    var onOutput: (ArraySlice<UInt8>) -> Void = { _ in }
    var onRemoteSize: (Int, Int) -> Void = { _, _ in }
    var onHideKeyboard: () -> Void = {}
    /// Output the phone missed is gone; the screen has to start over.
    var onReset: () -> Void = {}

    private var link: CompanionLink?
    private var task: Task<Void, Never>?
    private var offset = 0
    private var size: (cols: Int, rows: Int)?

    init(terminalID: UUID) { self.terminalID = terminalID }

    /// Safe to call again; used when the app returns to the foreground and by Retry.
    func start() {
        if case .ended = state { return }
        // While the app is locked nothing connects, so nothing can be read or typed behind the lock screen.
        guard task == nil, size != nil, !CompanionAppLock.shared.isLocked else { return }
        state = .connecting
        task = Task { [weak self] in
            var failures = 0
            while !Task.isCancelled {
                guard let self else { return }
                do {
                    try await self.runConnection { failures = 0 }
                    self.task = nil
                    return
                } catch CompanionLinkError.rejected(let reason) {
                    self.stopLink()
                    self.state = .stopped(reason)
                    self.task = nil
                    return
                } catch {
                    self.stopLink()
                    guard !Task.isCancelled else { return }
                    self.state = .reconnecting(error.localizedDescription)
                }
                failures += 1
                try? await Task.sleep(nanoseconds: UInt64(min(failures, 5)) * 1_000_000_000)
            }
        }
    }

    /// Detaches; the program keeps running on the Mac.
    func pause() {
        task?.cancel()
        task = nil
        stopLink()
    }

    private func stopLink() {
        link?.cancel()
        link = nil
    }

    /// Returns when the program ended, throws when the connection did.
    private func runConnection(onLive: () -> Void) async throws {
        let link = try await CompanionLink.open()
        try Task.checkCancellation()
        self.link = link
        var request = RemoteTerminalList.makeRequest(.attachTerminal)
        request.terminalID = terminalID
        request.streamResumeOffset = offset
        request.terminalCols = size?.cols
        request.terminalRows = size?.rows
        link.send(request)
        let response = try await link.receive(MobileTerminalResponse.self)
        guard response.status == .accepted else {
            throw CompanionLinkError.rejected(response.reason ?? "The Mac rejected the request.")
        }
        state = .live
        onLive()
        while true {
            let frame = try await link.receive(MobileTerminalFrame.self)
            try Task.checkCancellation()
            switch frame.kind {
            case .output:
                guard let start = frame.offset, let bytes = frame.bytes else { continue }
                if start != offset, offset != 0 { onReset() }
                offset = start + bytes.count
                onOutput([UInt8](bytes)[...])
            case .size:
                if let cols = frame.cols, let rows = frame.rows { onRemoteSize(cols, rows) }
            case .ended:
                stopLink()
                state = .ended(exitCode: frame.exitCode)
                return
            case .disconnected:
                throw CompanionLinkError.rejected(frame.reason ?? "The Mac ended the connection.")
            }
        }
    }

    // MARK: - Operation

    /// Typing is only possible while live: queued keystrokes arriving later, unseen, could do damage.
    func send(_ input: Data) {
        guard state == .live, let link else { return }
        var rest = input[...]
        while !rest.isEmpty {
            var request = RemoteTerminalList.makeRequest(.terminalInput)
            request.terminalInput = Data(rest.prefix(MobilePairingRequest.maximumTerminalInputBytes))
            link.send(request)
            rest = rest.dropFirst(MobilePairingRequest.maximumTerminalInputBytes)
        }
    }

    func resize(cols: Int, rows: Int) {
        size = (cols, rows)
        guard state == .live, let link else { return start() }
        var request = RemoteTerminalList.makeRequest(.terminalResize)
        request.terminalCols = cols
        request.terminalRows = rows
        link.send(request)
    }
}
