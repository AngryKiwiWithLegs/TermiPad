// Settings sections for the phone: pairing, the tools the phone may see and launch, and remote access.
// Every label that changes with the language reserves the width of its widest translation, so switching between
// Chinese and English moves nothing.
import AppKit
import SwiftData
import SwiftUI

/// `shown`, laid out in the space the longest of `all` needs, so switching the language moves nothing around it.
/// Multi-line text keeps the height of its tallest translation; single-line text the width of its widest, unwrapped.
struct ReservedText: View {
    let shown: String
    let all: [String]
    var alignment: Alignment = .topLeading
    var multiline = true

    var body: some View {
        ZStack(alignment: alignment) {
            ForEach(Array(all.enumerated()), id: \.offset) { _, text in
                Text(text).hidden()
            }
            Text(shown)
        }
        .lineLimit(multiline ? nil : 1)
        .fixedSize(horizontal: !multiline, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(shown)
    }
}

/// A one-line label from AppCopy, as wide as its widest translation. Never wraps.
struct StableText: View {
    let key: String
    let language: AppLanguage
    var alignment: Alignment = .leading

    var body: some View {
        ReservedText(shown: AppCopy.text(key, language: language),
                     all: AppLanguage.allCases.map { AppCopy.text(key, language: $0) },
                     alignment: alignment, multiline: false)
    }
}

/// A paragraph from AppCopy, as tall as its longest translation, so the rows below it stay put.
struct StableParagraph: View {
    let key: String
    let language: AppLanguage
    var alignment: Alignment = .topLeading

    var body: some View {
        ReservedText(shown: AppCopy.text(key, language: language),
                     all: AppLanguage.allCases.map { AppCopy.text(key, language: $0) },
                     alignment: alignment)
            .frame(maxWidth: .infinity, alignment: alignment)
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}

extension TerminalTool {
    @MainActor
    /// Hiding a tool from the phone also withdraws its launch permission and any confirmation-free session.
    func setShownOnPhone(_ shown: Bool) {
        showInMobileEntry = shown
        if !shown { setPhoneMayLaunch(false) }
    }

    @MainActor
    /// Only a tool shown on the phone can be launched from it.
    func setPhoneMayLaunch(_ allowed: Bool) {
        allowMobileLaunchRequest = allowed && showInMobileEntry
        if !allowMobileLaunchRequest { MobileLaunchSession.shared.invalidate(toolID: id) }
    }
}

struct MobileCompanionSection: View {
    let language: AppLanguage
    @ObservedObject private var pairingService = MobilePairingService.shared

    private func copy(_ key: String) -> String { AppCopy.text(key, language: language) }

    var body: some View {
        Section(copy("mobileCompanion")) {
            switch pairingService.state {
            case .listening(let code, _):
                Label { StableText(key: code == nil ? "mobileCompanionPairedOnly" : "mobileCompanionListening", language: language) }
                    icon: { Image(systemName: "dot.radiowaves.left.and.right") }
                    .font(.caption)
                    .foregroundStyle(.green)
                PairingButtons(
                    language: language,
                    acceptingNew: code != nil,
                    onToggleNew: { code == nil ? pairingService.acceptNewPhones() : pairingService.stopAcceptingNewPhones() },
                    onDisconnectAll: { pairingService.stopPairing() })
            case .failed(let message):
                HStack {
                    enableButton
                    Spacer()
                }
                Label(AppCopy.format("mobileCompanionFailed", message, language: language), systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.red)
            case .off:
                HStack(spacing: 8) {
                    enableButton
                    Spacer(minLength: 0)
                    StableText(key: "mobileCompanionOff", language: language, alignment: .trailing)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if case .listening(let code?, let fingerprint) = pairingService.state {
                HStack {
                    Text(copy("mobileCompanionPairingCode"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(code)
                        .font(.system(.body, design: .monospaced).bold())
                        .textSelection(.enabled)
                        .accessibilityIdentifier("settings-mobile-companion-code")
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(copy("mobileCompanionFingerprint"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(fingerprint)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                }
            }
            let active = pairingService.activePairedDevices
            if active.isEmpty {
                StableParagraph(key: "mobileCompanionNoPairedDevices", language: language)
            } else {
                ForEach(active) { device in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(device.displayName)
                                .font(.body)
                            Text(device.pairedAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(role: .destructive) { pairingService.revoke(id: device.id) } label: {
                            StableText(key: "mobileCompanionRevoke", language: language, alignment: .center)
                        }
                        .accessibilityIdentifier("settings-mobile-companion-revoke-\(device.id.uuidString)")
                    }
                }
            }
            if case .listening = pairingService.state {
                StableParagraph(key: "mobileCompanionButtonsHint", language: language)
            }
            StableParagraph(key: "mobileCompanionHint", language: language)
        }
    }

    private var enableButton: some View {
        Button { pairingService.startPairing() } label: { StableText(key: "mobileCompanionEnable", language: language, alignment: .center) }
            .accessibilityIdentifier("settings-mobile-companion-enable")
    }
}

/// The two pairing buttons: side by side when they fit, one above the other when they do not. They must never widen
/// the page, or the window squeezes the sidebar. Both languages reserve the same widths, so switching the language
/// never changes which arrangement is used.
struct PairingButtons: View {
    let language: AppLanguage
    let acceptingNew: Bool
    let onToggleNew: () -> Void
    let onDisconnectAll: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { buttons }
            VStack(alignment: .leading, spacing: 8) { buttons }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        Button(action: onToggleNew) {
            StableText(key: acceptingNew ? "mobileCompanionStopAccepting" : "mobileCompanionAcceptNew", language: language, alignment: .center)
        }
        .accessibilityIdentifier(acceptingNew ? "settings-mobile-companion-stop-accepting" : "settings-mobile-companion-accept-new")
        Button(role: .destructive, action: onDisconnectAll) {
            StableText(key: "mobileCompanionDisable", language: language, alignment: .center)
        }
        .accessibilityIdentifier("settings-mobile-companion-disable")
    }
}

/// Which tools the phone sees and may launch, without opening each tool's editor.
struct MobileEntryListSection: View {
    let language: AppLanguage
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \TerminalTool.name) private var tools: [TerminalTool]

    private func copy(_ key: String) -> String { AppCopy.text(key, language: language) }

    var body: some View {
        Section(copy("mobileEntryListTitle")) {
            if tools.isEmpty {
                StableParagraph(key: "mobileEntryListEmpty", language: language)
            } else {
                HStack(spacing: 16) {
                    Spacer()
                    StableText(key: "mobileEntryListShow", language: language, alignment: .center)
                    StableText(key: "mobileEntryListLaunch", language: language, alignment: .center)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                ForEach(tools) { tool in
                    HStack(spacing: 16) {
                        Text(tool.name)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        column("mobileEntryListShow") {
                            Toggle(copy("mobileEntryShowInApp"), isOn: Binding(
                                get: { tool.showInMobileEntry },
                                set: { tool.setShownOnPhone($0); save() }))
                                .accessibilityIdentifier("settings-mobile-entry-show-\(tool.name)")
                        }
                        column("mobileEntryListLaunch") {
                            Toggle(copy("mobileEntryAllowLaunch"), isOn: Binding(
                                get: { tool.allowMobileLaunchRequest },
                                set: { tool.setPhoneMayLaunch($0); save() }))
                                .disabled(!tool.showInMobileEntry)
                                .accessibilityIdentifier("settings-mobile-entry-launch-\(tool.name)")
                        }
                    }
                }
            }
            StableParagraph(key: "mobileEntryListHint", language: language)
        }
    }

    /// A checkbox centred under its column heading, as wide as the heading in either language.
    private func column<Content: View>(_ headingKey: String, @ViewBuilder content: () -> Content) -> some View {
        StableText(key: headingKey, language: language, alignment: .center)
            .font(.caption)
            .hidden()
            .overlay { content().toggleStyle(.checkbox).labelsHidden() }
    }

    private func save() {
        try? modelContext.save()
    }
}

/// Remote access through Tailscale. A plain switch with a visible label, so VoiceOver and other accessibility
/// actions can turn it on.
struct MobileTunnelRow: View {
    let language: AppLanguage
    @ObservedObject private var tunnelService = TailnetTunnelService.shared
    @AppStorage(TailnetTunnelService.enabledDefaultsKey) private var isEnabled = false

    var body: some View {
        HStack {
            Toggle(isOn: Binding(get: { isEnabled }, set: { tunnelService.setEnabled($0) })) {
                Text(AppCopy.text("mobileTunnel", language: language))
            }
            .toggleStyle(.switch)
            .accessibilityIdentifier("settings-mobile-tunnel-toggle")
            Spacer()
            switch tunnelService.state {
            case .off:
                Text(AppCopy.text("mobileTunnelOff", language: language))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .detecting:
                ProgressView().controlSize(.small)
            case .ready(let endpoint):
                Label(AppCopy.format("mobileTunnelReady", endpoint, language: language), systemImage: "checkmark.shield")
                    .font(.caption)
                    .foregroundStyle(.green)
            case .failed(let message):
                Label(AppCopy.format("mobileTunnelFailed", message, language: language), systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }
}

/// A segmented control whose segments keep one width in every language. SwiftUI sizes segments to their titles, so
/// the control grew and shrank when the language changed.
struct FixedSegmentedPicker<Value: Hashable>: NSViewRepresentable {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value
    var segmentWidth: CGFloat = 76

    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl()
        control.trackingMode = .selectOne
        control.target = context.coordinator
        control.action = #selector(Coordinator.changed(_:))
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.parent = self
        control.segmentCount = options.count
        for (index, option) in options.enumerated() {
            control.setLabel(option.title, forSegment: index)
            control.setWidth(segmentWidth, forSegment: index)
        }
        if let index = options.firstIndex(where: { $0.value == selection }) {
            control.selectedSegment = index
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSSegmentedControl, context: Context) -> CGSize? {
        nsView.fittingSize
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject {
        var parent: FixedSegmentedPicker

        init(parent: FixedSegmentedPicker) { self.parent = parent }

        @objc func changed(_ control: NSSegmentedControl) {
            guard parent.options.indices.contains(control.selectedSegment) else { return }
            parent.selection = parent.options[control.selectedSegment].value
        }
    }
}
