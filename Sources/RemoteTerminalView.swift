// M6 remote terminals on the Mac (docs/m6-remote-terminal.md): the list of sessions TermiPad runs, and a live view of the
// selected one. Phone and Mac operate the same session, like two people sharing one screen.
import SwiftTerm
import SwiftUI

struct RemoteTerminalView: View {
    let language: AppLanguage
    @ObservedObject private var service = TerminalSessionService.shared
    @ObservedObject private var window = RemoteAllowWindow.shared
    @State private var selection: UUID?
    @State private var errorMessage: String?
    /// Only after the user asked for a terminal: merely passing this page in the sidebar must not take the keyboard.
    @State private var takesKeyboard = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SwiftUI.Label(
                    AppCopy.text(window.isOpen ? "remoteTerminalReachable" : "remoteTerminalUnreachable", language: language),
                    systemImage: window.isOpen ? "iphone.radiowaves.left.and.right" : "iphone.slash")
                    .font(.caption)
                    .foregroundStyle(window.isOpen ? .green : .secondary)
                Spacer()
                Button(AppCopy.text("remoteTerminalNew", language: language), systemImage: "plus", action: openShell)
                    .accessibilityIdentifier("remote-terminal-new")
            }
            if let errorMessage {
                Text(errorMessage).font(.caption).foregroundStyle(.red)
            }
            if service.sessions.isEmpty {
                ContentUnavailableView {
                    Label(AppCopy.text("remoteTerminalEmpty", language: language), systemImage: "terminal")
                } description: {
                    AppCopy.reserved("remoteTerminalEmptyHint", language: language)
                }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(service.sessions) { session in
                            SessionTab(
                                session: session, isSelected: session.id == selectedSession?.id, language: language,
                                onSelect: {
                                    takesKeyboard = true
                                    selection = session.id
                                }, onClose: { service.close(session) })
                        }
                    }
                }
                if let selectedSession {
                    SessionScreen(session: selectedSession, takesKeyboard: takesKeyboard)
                        .id(selectedSession.id)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        .padding()
        .navigationTitle(AppCopy.text("sidebarRemoteTerminals", language: language))
    }

    private var selectedSession: TerminalSession? {
        service.session(id: selection) ?? service.sessions.last
    }

    private func openShell() {
        do {
            takesKeyboard = true
            selection = try service.openShell().id
            errorMessage = nil
        } catch {
            errorMessage = AppCopy.text("remoteTerminalStartFailed", language: language)
        }
    }
}

private struct SessionTab: View {
    @ObservedObject var session: TerminalSession
    let isSelected: Bool
    let language: AppLanguage
    let onSelect: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Button(action: onSelect) {
                HStack(spacing: 6) {
                    Circle().fill(session.isRunning ? Color.green : Color.secondary).frame(width: 7, height: 7)
                    Text(session.title).lineLimit(1)
                    Text(session.startedAt, style: .time).foregroundStyle(.secondary)
                    if !session.isRunning {
                        Text(session.exitCode.map { "exit \($0)" } ?? "—")
                            .foregroundStyle(session.exitCode == 0 ? Color.secondary : Color.red)
                    }
                }
            }
            .buttonStyle(.plain)
            Button(action: onClose) { Image(systemName: "xmark") }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help(AppCopy.text(session.isRunning ? "remoteTerminalEnd" : "remoteTerminalRemove", language: language))
        }
        .font(.callout)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(isSelected ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.08), in: Capsule())
    }
}

/// SwiftTerm's view, following one session.
private struct SessionScreen: NSViewRepresentable {
    let session: TerminalSession
    let takesKeyboard: Bool

    func makeCoordinator() -> Coordinator { Coordinator(session: session) }

    func makeNSView(context: Context) -> ViewerTerminalView {
        let view = ViewerTerminalView(frame: NSRect(x: 0, y: 0, width: 640, height: 400))
        view.terminalDelegate = context.coordinator
        context.coordinator.attach(view)
        view.takesKeyboard = takesKeyboard
        return view
    }

    func updateNSView(_ view: ViewerTerminalView, context: Context) {}

    static func dismantleNSView(_ view: ViewerTerminalView, coordinator: Coordinator) {
        coordinator.detach()
    }

    final class Coordinator: NSObject, TerminalViewDelegate {
        private let session: TerminalSession
        private let viewerID = UUID()
        private weak var view: ViewerTerminalView?
        private var offset = 0
        /// The size that fits this view; used again as soon as someone types here.
        private var ownSize: (cols: Int, rows: Int)?

        init(session: TerminalSession) { self.session = session }

        @MainActor func attach(_ view: ViewerTerminalView) {
            self.view = view
            session.addViewer(viewerID) { [weak self] in self?.refresh() }
            refresh()
        }

        @MainActor func detach() { session.removeViewer(viewerID) }

        @MainActor private func refresh() {
            guard let view else { return }
            let terminal = view.getTerminal()
            // Someone else (the phone) decides the size right now: show its layout instead of a garbled one.
            if ownSize != nil, terminal.cols != session.size.cols || terminal.rows != session.size.rows {
                terminal.resize(cols: session.size.cols, rows: session.size.rows)
                view.needsDisplay = true
            }
            let chunk = session.output.read(from: offset, limit: .max)
            offset = chunk.offset + chunk.bytes.count
            view.show([UInt8](chunk.bytes)[...])
        }

        func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
            MainActor.assumeIsolated {
                ownSize = (newCols, newRows)
                session.resize(cols: newCols, rows: newRows)
            }
        }

        func send(source: TerminalView, data: ArraySlice<UInt8>) {
            MainActor.assumeIsolated {
                if let ownSize { session.resize(cols: ownSize.cols, rows: ownSize.rows) }
                session.send(Data(data))
            }
        }

        func setTerminalTitle(source: TerminalView, title: String) {}
        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
        func scrolled(source: TerminalView, position: Double) {}
        func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
        // Programs in the session must not read or replace this Mac's clipboard.
        func clipboardCopy(source: TerminalView, content: Data) {}
    }
}

final class ViewerTerminalView: TerminalView {
    var takesKeyboard = false
    private var isShowing = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard takesKeyboard, let window else { return }
        // Not during the layout pass that is still adding this view.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            window.makeFirstResponder(self)
        }
    }

    func show(_ bytes: ArraySlice<UInt8>) {
        guard !bytes.isEmpty else { return }
        isShowing = true
        feed(byteArray: bytes)
        isShowing = false
    }

    /// While output is being shown, anything "sent" is the emulator answering a query. The session answers those itself.
    override func send(source: Terminal, data: ArraySlice<UInt8>) {
        guard !isShowing else { return }
        super.send(source: source, data: data)
    }
}
