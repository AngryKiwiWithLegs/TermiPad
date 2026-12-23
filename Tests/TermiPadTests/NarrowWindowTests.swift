import AppKit
import SwiftData
import SwiftUI
import XCTest
@testable import TermiPad

/// The narrowest window (680 points) leaves about 460 for the page beside a 220-point sidebar. A page that needs more
/// squeezes the sidebar and clips its labels, so every page must fit in that width in both languages.
@MainActor
final class NarrowWindowTests: XCTestCase {
    static let pageWidth = TermiPadWorkspaceMetrics.minimumSize.width - 220

    private func requiredWidth<V: View>(_ view: V, container: ModelContainer) -> CGFloat {
        let controller = NSHostingController(rootView: view.modelContainer(container))
        return controller.sizeThatFits(in: CGSize(width: Self.pageWidth, height: 2_000)).width
    }

    func testPairingButtonsFitTheNarrowestPage() throws {
        let container = try TermiPadDataStore.makeContainer(isStoredInMemoryOnly: true)
        // The page's own padding and the form's insets take about 90 points.
        let room = Self.pageWidth - 90
        for language in AppLanguage.allCases {
            for acceptingNew in [true, false] {
                let buttons = PairingButtons(language: language, acceptingNew: acceptingNew, onToggleNew: {}, onDisconnectAll: {})
                let controller = NSHostingController(rootView: buttons.modelContainer(container))
                XCTAssertLessThanOrEqual(controller.sizeThatFits(in: CGSize(width: room, height: 400)).width, room,
                                         "\(language.rawValue) acceptingNew=\(acceptingNew)")
            }
        }
    }

    func testEveryPageFitsTheNarrowestWindow() throws {
        let container = try TermiPadDataStore.makeContainer(isStoredInMemoryOnly: true)
        container.mainContext.insert(TerminalTool(name: "top", executablePath: "/usr/bin/top", commandTemplate: "top"))
        for language in AppLanguage.allCases {
            UserDefaults.standard.set(language.rawValue, forKey: "TermiPad.language")
            let pages: [(String, AnyView)] = [
                ("settings", AnyView(PreferencesView(embeddedInNavigation: true))),
                ("discovery", AnyView(DiscoveryPreviewView(language: language))),
                ("install", AnyView(InstallEnvironmentView(language: language))),
                ("workbench", AnyView(TaskPolicyWorkbenchView(language: language))),
                ("terminals", AnyView(RemoteTerminalView(language: language))),
                ("inbox", AnyView(CandidateInboxView(candidates: [], language: language, onAccept: { _ in }, onIgnore: { _ in }, onRestore: { _ in }))),
            ]
            for (name, page) in pages {
                let width = requiredWidth(page, container: container)
                XCTAssertLessThanOrEqual(width, Self.pageWidth, "\(name) in \(language.rawValue) needs \(width)")
            }
        }
    }
}

/// The open search field takes only the room the other toolbar controls leave.
final class ToolbarSearchLayoutTests: XCTestCase {
    func testTheSearchFieldNeverTakesTheOtherControlsRoom() {
        let narrowestPage = TermiPadWorkspaceMetrics.minimumSize.width - 220
        XCTAssertNil(ToolbarSearchLayout.fieldWidth(detailWidth: narrowestPage),
                     "In the narrowest window the field opens above the page, not in the toolbar.")
        for width in stride(from: narrowestPage, through: 1600, by: 10) {
            guard let field = ToolbarSearchLayout.fieldWidth(detailWidth: width) else { continue }
            XCTAssertLessThanOrEqual(field - 36 + ToolbarSearchLayout.fixedControlsWidth, width)
            XCTAssertGreaterThanOrEqual(field, ToolbarSearchLayout.narrowest)
            XCTAssertLessThanOrEqual(field, ToolbarSearchLayout.widest)
        }
        XCTAssertEqual(ToolbarSearchLayout.fieldWidth(detailWidth: 960), ToolbarSearchLayout.widest)
    }
}
