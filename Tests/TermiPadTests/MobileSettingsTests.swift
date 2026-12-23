import SwiftData
import SwiftUI
import XCTest
@testable import TermiPad

/// Settings for the phone: pairing new phones, the per-tool list, and labels that keep their width across languages.
@MainActor
final class MobileSettingsTests: XCTestCase {
    func testPairingCodeGateRefusesEveryCodeOnceClosed() {
        let gate = PairingCodeGate()
        XCTAssertFalse(gate.accepts(""), "Nothing is accepted before a code is shown")
        gate.set("042913")
        XCTAssertTrue(gate.accepts("042913"))
        XCTAssertFalse(gate.accepts("042914"))
        gate.set(nil)
        XCTAssertFalse(gate.accepts("042913"), "After Stop Accepting New Phones the old code no longer pairs")
        XCTAssertNil(gate.current)
    }

    func testStopAcceptingOnlyActsWhileListening() throws {
        let service = MobilePairingService.shared
        guard case .off = service.state else { throw XCTSkip("The pairing listener of this process is in use") }
        service.stopAcceptingNewPhones()
        XCTAssertEqual(service.state, .off, "It does not start or stop anything by itself")
    }

    /// Pairing that was never turned on, or was turned off with Disconnect All Phones, stays off after a restart.
    func testPairingStaysOffAfterARestartUnlessItWasOn() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "MobileSettingsTests-\(UUID().uuidString)"))
        let service = MobilePairingService.shared
        guard case .off = service.state else { throw XCTSkip("The pairing listener of this process is in use") }
        service.restoreIfNeeded(defaults: defaults)
        XCTAssertEqual(service.state, .off, "Never turned on: nothing listens")
        defaults.set(false, forKey: MobilePairingService.enabledDefaultsKey)
        service.restoreIfNeeded(defaults: defaults)
        XCTAssertEqual(service.state, .off, "Turned off: nothing listens")
    }

    func testDisconnectAllPhonesIsRemembered() {
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: MobilePairingService.enabledDefaultsKey)
        defer { defaults.set(saved, forKey: MobilePairingService.enabledDefaultsKey) }
        defaults.set(true, forKey: MobilePairingService.enabledDefaultsKey)
        MobilePairingService.shared.stopPairing()
        XCTAssertFalse(defaults.bool(forKey: MobilePairingService.enabledDefaultsKey))
    }

    func testHidingAToolFromThePhoneWithdrawsLaunchAndItsSession() {
        let tool = TerminalTool(name: "top", executablePath: "/usr/bin/top", commandTemplate: "top")
        tool.setShownOnPhone(true)
        tool.setPhoneMayLaunch(true)
        XCTAssertTrue(tool.allowMobileLaunchRequest)

        let session = MobileLaunchSession.shared
        session.recordConfirmation(toolID: tool.id)
        XCTAssertTrue(session.canSkipConfirmation(policy: .perSession, toolID: tool.id, commandTemplate: "top"))
        tool.setShownOnPhone(false)
        XCTAssertFalse(tool.allowMobileLaunchRequest)
        XCTAssertFalse(session.canSkipConfirmation(policy: .perSession, toolID: tool.id, commandTemplate: "top"),
                       "A confirmation from before must not launch a hidden tool")
    }

    func testOnlyAToolShownOnThePhoneMayBeLaunchedFromIt() {
        let tool = TerminalTool(name: "top", executablePath: "/usr/bin/top", commandTemplate: "top")
        tool.setPhoneMayLaunch(true)
        XCTAssertFalse(tool.allowMobileLaunchRequest)
    }

    /// Every new label has both translations, so StableText can reserve the wider one.
    func testNewLabelsExistInBothLanguages() {
        let keys = ["mobileCompanionStopAccepting", "mobileCompanionAcceptNew", "mobileCompanionPairedOnly",
                    "mobileCompanionDisable", "mobileCompanionButtonsHint", "mobileEntryListTitle", "mobileEntryListHint",
                    "mobileEntryListEmpty", "mobileEntryListShow", "mobileEntryListLaunch"]
        for key in keys {
            let chinese = AppCopy.text(key, language: .simplifiedChinese)
            let english = AppCopy.text(key, language: .english)
            XCTAssertNotEqual(chinese, key, key)
            XCTAssertNotEqual(english, key, key)
            XCTAssertNotEqual(chinese, english, key)
        }
    }

    /// Switching the language must not move anything: each label is as wide in Chinese as in English.
    func testStableTextKeepsItsWidthAcrossLanguages() {
        for key in ["mobileCompanionStopAccepting", "mobileCompanionAcceptNew", "mobileCompanionDisable",
                    "mobileCompanionRevoke", "mobileEntryListShow", "mobileEntryListLaunch", "mobileCompanionPairedOnly"] {
            let widths = AppLanguage.allCases.map {
                NSHostingView(rootView: StableText(key: key, language: $0)).fittingSize
            }
            XCTAssertEqual(widths.first, widths.last, key)
            XCTAssertGreaterThan(widths[0].width, 20, key)
        }
    }

    /// The tool list keeps its columns in place in both languages. With TERMIPAD_PAGE_IMAGE set it also writes
    /// both pictures (path-zh.png, path-en.png) to look at.
    func testToolListColumnsStayInPlaceAcrossLanguages() throws {
        let container = try ModelContainer(for: TerminalTool.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let tool = TerminalTool(name: "top", executablePath: "/usr/bin/top", commandTemplate: "top")
        tool.setShownOnPhone(true)
        container.mainContext.insert(tool)
        container.mainContext.insert(TerminalTool(name: "a-much-longer-tool-name-than-usual", executablePath: "/bin/ls", commandTemplate: "ls"))
        var sizes: [CGSize] = []
        for language in AppLanguage.allCases {
            let host = NSHostingView(rootView: VStack(spacing: 0) {
                Form {
                    MobileCompanionSection(language: language)
                    MobileEntryListSection(language: language)
                }
                .formStyle(.grouped)
                .scrollDisabled(true)
            }
            .frame(width: 560)
            .modelContainer(container))
            host.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
            sizes.append(host.fittingSize)
            host.frame = NSRect(origin: .zero, size: NSSize(width: 560, height: 560))
            host.layoutSubtreeIfNeeded()
            if let path = ProcessInfo.processInfo.environment["TERMIPAD_PAGE_IMAGE"],
               let image = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: image)
                try image.representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: "\(path)-\(language.rawValue).png"))
            }
        }
        XCTAssertEqual(sizes[0], sizes[1], "Nothing grows or shrinks when the language changes")
    }
}
