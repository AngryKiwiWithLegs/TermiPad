import AppKit
import SwiftData
import SwiftUI
import XCTest
@testable import TermiPad

/// Pictures every page of the main window in Chinese and in English, so a reviewer can check that switching the
/// language moves nothing. Runs only when TERMIPAD_PAGE_IMAGE names a folder: it opens windows.
@MainActor
final class LanguageLayoutTests: XCTestCase {
    static let pages = ["__all_tools__", "__candidate_inbox__", "__favorite_tools__", "__hidden_tools__",
                        "__discovery_preview__", "__install_environment__", "__task_workbench__",
                        "__remote_terminals__", "__settings__"]

    func testPicturesOfEveryPageInBothLanguages() throws {
        guard let folder = ProcessInfo.processInfo.environment["TERMIPAD_PAGE_IMAGE"] else {
            throw XCTSkip("Set TERMIPAD_PAGE_IMAGE to a folder to picture the pages")
        }
        let defaults = UserDefaults.standard
        let savedLanguage = defaults.string(forKey: "TermiPad.language")
        defaults.set(true, forKey: "TermiPad.hasCompletedOnboarding")
        defer {
            defaults.set(savedLanguage, forKey: "TermiPad.language")
            unsetenv("TERMIPAD_UI_TEST_OPEN_PAGE")
        }
        let container = try TermiPadDataStore.makeContainer(isStoredInMemoryOnly: true)
        let tool = TerminalTool(name: "top", executablePath: "/usr/bin/top", commandTemplate: "top")
        tool.setShownOnPhone(true)
        container.mainContext.insert(tool)
        container.mainContext.insert(TerminalTool(name: "ripgrep", executablePath: "/opt/homebrew/bin/rg", commandTemplate: "rg"))
        let only = ProcessInfo.processInfo.environment["TERMIPAD_PAGE_ONLY"]
        let height = Double(ProcessInfo.processInfo.environment["TERMIPAD_PAGE_HEIGHT"] ?? "") ?? 780
        let width = Double(ProcessInfo.processInfo.environment["TERMIPAD_PAGE_WIDTH"] ?? "") ?? 1180
        for page in Self.pages where only == nil || only == page {
            setenv("TERMIPAD_UI_TEST_OPEN_PAGE", page, 1)
            for language in AppLanguage.allCases {
                defaults.set(language.rawValue, forKey: "TermiPad.language")
                let controller = NSHostingController(rootView: AnyView(LaunchpadView().modelContainer(container)))
                let window = NSWindow(contentViewController: controller)
                window.isReleasedWhenClosed = false
                window.styleMask = [.titled, .closable, .resizable, .fullSizeContentView]
                window.setContentSize(NSSize(width: width, height: height))
                window.setFrameOrigin(NSPoint(x: -4000, y: 0))
                window.orderBack(nil)
                RunLoop.current.run(until: Date().addingTimeInterval(1.2))
                let frameView = window.contentView!.superview!
                if let image = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) {
                    frameView.cacheDisplay(in: frameView.bounds, to: image)
                    let name = page.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
                    try image.representation(using: .png, properties: [:])?
                        .write(to: URL(fileURLWithPath: "\(folder)/\(name)-\(language.rawValue).png"))
                }
                window.close()
            }
        }
        if only == nil || only == "edit_tool" {
            for language in AppLanguage.allCases {
                let view = ToolEditView(language: language, tool: tool, onDeleted: {})
                    .frame(width: 620, height: max(height, 1400))
                    .modelContainer(container)
                let host = NSHostingView(rootView: view)
                host.frame = NSRect(x: 0, y: 0, width: 620, height: max(height, 1400))
                let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.contentView = host
                window.setFrameOrigin(NSPoint(x: -4000, y: 0))
                window.orderBack(nil)
                RunLoop.current.run(until: Date().addingTimeInterval(1.2))
                if let image = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                    host.cacheDisplay(in: host.bounds, to: image)
                    try image.representation(using: .png, properties: [:])?
                        .write(to: URL(fileURLWithPath: "\(folder)/edit_tool-\(language.rawValue).png"))
                }
                window.close()
            }
        }
    }
}
