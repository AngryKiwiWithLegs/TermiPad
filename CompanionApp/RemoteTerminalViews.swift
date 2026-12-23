// M6 remote terminal (docs/m6-remote-terminal.md): the Terminals tab and the full-screen terminal.
import SwiftTerm
import SwiftUI
import UIKit

struct OpenedTerminal: Identifiable, Equatable {
    let id: UUID
    let title: String
}

struct RemoteTerminalsTab: View {
    @Binding var opened: OpenedTerminal?
    let isPaired: Bool
    @StateObject private var list = RemoteTerminalList()
    @AppStorage("terminalFontSize") private var fontSize = 12.0

    var body: some View {
        List {
            Section {
                Button {
                    Task {
                        if let id = await list.openShell(cols: startingCols) { opened = OpenedTerminal(id: id, title: "Shell") }
                    }
                } label: {
                    SwiftUI.Label("New Terminal", systemImage: "plus")
                }
                .disabled(!isPaired || list.isBusy)
                .accessibilityIdentifier("companion-terminal-new")
                if let message = isPaired ? list.errorMessage : CompanionLinkError.notPaired.errorDescription {
                    SwiftUI.Label(message, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            } footer: {
                Text("Runs on your Mac with your own account. Needs “Today's Remote Window” to be open on the Mac.")
            }
            if !list.terminals.isEmpty {
                Section("On the Mac") {
                    ForEach(list.terminals) { terminal in
                        Button { opened = OpenedTerminal(id: terminal.id, title: terminal.title) } label: {
                            row(terminal)
                        }
                        .swipeActions {
                            Button(terminal.isRunning ? "End" : "Remove", role: .destructive) {
                                Task { await list.close(terminal.id) }
                            }
                        }
                    }
                }
            }
        }
        .overlay { if list.isBusy && list.terminals.isEmpty { ProgressView() } }
        .refreshable { await list.refresh() }
        .task(id: opened) { if isPaired, opened == nil { await list.refresh() } }
    }

    /// The shell draws its first prompt before the terminal page reports its size, so it starts at the upright width.
    private var startingCols: Int {
        let cell = ("W" as NSString).size(
            withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)])
        let screen = UIScreen.main.bounds
        return Int(min(screen.width, screen.height) / cell.width)
    }

    private func row(_ terminal: MobileTerminalSummary) -> some View {
        HStack {
            Circle().fill(terminal.isRunning ? .green : .secondary).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(terminal.title).foregroundStyle(.primary)
                Text(terminal.startedAt, style: .relative).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !terminal.isRunning {
                Text(terminal.exitCode.map { "exit \($0)" } ?? "ended" as LocalizedStringKey)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
    }
}

struct RemoteTerminalScreen: View {
    let terminal: OpenedTerminal
    @StateObject private var session: RemoteTerminalSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var appLock = CompanionAppLock.shared
    @AppStorage("terminalFontSize") private var fontSize = 12.0

    init(terminal: OpenedTerminal) {
        self.terminal = terminal
        _session = StateObject(wrappedValue: RemoteTerminalSession(terminalID: terminal.id))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                statusBar
                TerminalScreen(session: session, fontSize: fontSize)
            }
            .background(Color.black)
            .navigationTitle(terminal.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { session.onHideKeyboard() } label: { Image(systemName: "keyboard.chevron.compact.down") }
                        .accessibilityLabel("Hide keyboard")
                    Button { fontSize = max(7, fontSize - 1) } label: { Image(systemName: "textformat.size.smaller") }
                        .accessibilityLabel("Smaller text")
                    Button { fontSize = min(24, fontSize + 1) } label: { Image(systemName: "textformat.size.larger") }
                        .accessibilityLabel("Larger text")
                }
            }
        }
        .preferredColorScheme(.dark)
        .onChange(of: scenePhase) { phase in
            if phase == .active { session.start() } else if phase == .background { session.pause() }
        }
        .onChange(of: appLock.isLocked) { if !$0 { session.start() } }
        .onDisappear { session.pause() }
    }

    @ViewBuilder
    private var statusBar: some View {
        switch session.state {
        case .live:
            EmptyView()
        case .connecting:
            banner(localized("Connecting to your Mac…"), showsProgress: true)
        case .reconnecting(let reason):
            banner(String(format: localized("Reconnecting… %@"), reason), showsProgress: true)
        case .ended(let exitCode):
            banner(exitCode.map { String(format: localized("Ended with exit code %lld"), $0) } ?? localized("Ended"))
        case .stopped(let reason):
            banner(reason) { Button("Retry") { session.start() } }
        }
    }

    private func banner(
        _ text: String, showsProgress: Bool = false, @ViewBuilder action: () -> some View = { EmptyView() }
    ) -> some View {
        HStack(spacing: 8) {
            if showsProgress { ProgressView().controlSize(.small) }
            Text(text).font(.footnote).accessibilityIdentifier("companion-terminal-status")
            Spacer(minLength: 0)
            action()
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

/// SwiftTerm's view; its keyboard bar has Esc, Ctrl, Tab, the arrows, and common symbols.
private struct TerminalScreen: UIViewRepresentable {
    let session: RemoteTerminalSession
    let fontSize: Double

    func makeCoordinator() -> Coordinator { Coordinator(session: session) }

    func makeUIView(context: Context) -> ViewerTerminalView {
        let view = ViewerTerminalView(
            frame: CGRect(x: 0, y: 0, width: 320, height: 400),
            font: .monospacedSystemFont(ofSize: fontSize, weight: .regular))
        view.nativeBackgroundColor = .black
        view.nativeForegroundColor = UIColor(white: 0.9, alpha: 1)
        view.keyboardAppearance = .dark
        view.keepKeyBarClearOfTheCutout()
        view.terminalDelegate = context.coordinator
        context.coordinator.attach(view)
        DispatchQueue.main.async { _ = view.becomeFirstResponder() }
        return view
    }

    func updateUIView(_ view: ViewerTerminalView, context: Context) {
        if view.font.pointSize != fontSize {
            view.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        }
    }

    final class Coordinator: NSObject, TerminalViewDelegate {
        private let session: RemoteTerminalSession
        private weak var view: ViewerTerminalView?
        /// The size that fits this screen, and whether another viewer's size is being shown instead.
        private var ownSize: (cols: Int, rows: Int)?
        private var showsForeignSize = false

        init(session: RemoteTerminalSession) { self.session = session }

        @MainActor func attach(_ view: ViewerTerminalView) {
            self.view = view
            session.onOutput = { [weak view] in view?.show($0) }
            session.onReset = { [weak view] in view?.show(Array("\u{1b}c".utf8)[...]) }
            session.onHideKeyboard = { [weak view] in _ = view?.resignFirstResponder() }
            session.onRemoteSize = { [weak self] cols, rows in
                guard let self, let view = self.view else { return }
                self.showsForeignSize = true
                view.getTerminal().resize(cols: cols, rows: rows)
                view.setNeedsDisplay()
            }
        }

        func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
            MainActor.assumeIsolated {
                // Before the first layout the view reports a size that fits nothing.
                guard newCols >= 10, newRows >= 4, source.window != nil else { return }
                ownSize = (newCols, newRows)
                showsForeignSize = false
                session.resize(cols: newCols, rows: newRows)
            }
        }

        func send(source: TerminalView, data: ArraySlice<UInt8>) {
            MainActor.assumeIsolated {
                // Whoever types decides the size.
                if showsForeignSize, let ownSize {
                    showsForeignSize = false
                    source.getTerminal().resize(cols: ownSize.cols, rows: ownSize.rows)
                    session.resize(cols: ownSize.cols, rows: ownSize.rows)
                }
                session.send(Data(data))
            }
        }

        func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
            guard let url = URL(string: link), ["http", "https"].contains(url.scheme?.lowercased()) else { return }
            MainActor.assumeIsolated { UIApplication.shared.open(url) }
        }

        func setTerminalTitle(source: TerminalView, title: String) {}
        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
        func scrolled(source: TerminalView, position: Double) {}
        func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
        // Programs on the Mac must not read or replace the phone's clipboard.
        func clipboardCopy(source: TerminalView, content: Data) {}
    }
}

final class ViewerTerminalView: TerminalView {
    private var isShowing = false
    private var hasChosenKeyboard = false

    /// Commands are typed in English, so the terminal opens with that keyboard; the globe key still switches.
    override var textInputMode: UITextInputMode? {
        guard !hasChosenKeyboard else { return super.textInputMode }
        return UITextInputMode.activeInputModes.first { $0.primaryLanguage?.hasPrefix("en") == true }
            ?? super.textInputMode
    }

    private weak var keyBar: TerminalAccessory?

    /// Held sideways, the camera cutout would cover the first key, esc.
    func keepKeyBarClearOfTheCutout() {
        guard let bar = inputAccessoryView as? TerminalAccessory else { return }
        keyBar = bar
        inputAccessoryView = KeyBarContainer(bar)
    }

    override func insertText(_ text: String) {
        // The emulator only looks for ctrl on a key bar that it owns directly.
        if let keyBar, keyBar.controlModifier {
            keyBar.controlModifier = false
            controlModifier = true
        }
        super.insertText(text)
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        // From here on the user's own choice counts, also when the keyboard is reloaded.
        if became { DispatchQueue.main.async { [weak self] in self?.hasChosenKeyboard = true } }
        return became
    }

    func show(_ bytes: ArraySlice<UInt8>) {
        isShowing = true
        feed(byteArray: bytes)
        isShowing = false
    }

    /// While output is being shown, anything "sent" is the emulator answering a query. The Mac answers those itself.
    override func send(source: Terminal, data: ArraySlice<UInt8>) {
        guard !isShowing else { return }
        super.send(source: source, data: data)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // The first layout may have happened before the view was in a window and was ignored then.
        guard window != nil else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let terminal = self.getTerminal()
            self.terminalDelegate?.sizeChanged(source: self, newCols: terminal.cols, newRows: terminal.rows)
        }
    }
}

private final class KeyBarContainer: UIInputView {
    private let bar: TerminalAccessory

    init(_ bar: TerminalAccessory) {
        self.bar = bar
        super.init(frame: bar.frame, inputViewStyle: .keyboard)
        overrideUserInterfaceStyle = .dark
        addSubview(bar)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let frame = bounds.inset(by: UIEdgeInsets(top: 0, left: safeAreaInsets.left, bottom: 0, right: safeAreaInsets.right))
        guard bar.frame != frame else { return }
        // The bar rebuilds its keys for a new width only when `bounds` is set.
        bar.bounds = CGRect(origin: .zero, size: frame.size)
        bar.center = CGPoint(x: frame.midX, y: frame.midY)
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }
}
