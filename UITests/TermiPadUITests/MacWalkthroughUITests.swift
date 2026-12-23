import Carbon
import XCTest

/// Walks through the Mac app the way a new user does. Tool data is in memory (`TERMIPAD_UI_TEST_MODE`), commands are
/// only copied, and the clipboard is put back afterwards.
final class MacWalkthroughUITests: XCTestCase {
    private var app: XCUIApplication!
    private var clipboard: String?
    private var inputSource: TISInputSource?

    override func setUpWithError() throws {
        continueAfterFailure = false
        clipboard = NSPasteboard.general.string(forType: .string)
        // A Chinese input method would turn typed text into candidates and cover the fields with its window.
        inputSource = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
        TISSelectInputSource(TISCopyCurrentASCIICapableKeyboardInputSource()?.takeRetainedValue())
    }

    override func tearDownWithError() throws {
        if app != nil { snapshot("last-state") }
        app?.terminate()
        if let inputSource { TISSelectInputSource(inputSource) }
        NSPasteboard.general.clearContents()
        if let clipboard { NSPasteboard.general.setString(clipboard, forType: .string) }
    }

    func testAddLaunchEditAndDeleteATool() throws {
        launch(["-TermiPad.language", "en"])
        addTool(name: "demo-tool", path: "", command: "echo {{who}}")
        snapshot("library")

        tile("demo-tool").click()
        let who = app.sheets.textFields.firstMatch
        XCTAssertTrue(who.waitForExistence(timeout: 5), "A template with variables asks for them first.")
        app.sheets.buttons["Launch"].click()
        XCTAssertTrue(app.staticTexts["Please fill in first: who."].waitForExistence(timeout: 5))
        dismissMessage()
        who.click()
        who.typeText("it's me")
        snapshot("variables")
        app.sheets.buttons["Launch"].click()
        dismissMessage()
        XCTAssertEqual(NSPasteboard.general.string(forType: .string), #"echo 'it'"'"'s me'"#)

        openEditor(of: "demo-tool")
        let command = app.sheets.textFields.element(boundBy: 0)
        replaceText(of: command, with: "echo cancelled")
        snapshot("edit")
        app.buttons["tool-edit-cancel"].click()
        openEditor(of: "demo-tool")
        XCTAssertEqual(command.value as? String, "echo {{who}}", "Cancel must not keep the edit.")
        replaceText(of: command, with: "echo done")
        app.sheets.buttons["Done"].click()
        tile("demo-tool").click()
        dismissMessage()
        XCTAssertEqual(NSPasteboard.general.string(forType: .string), "echo done")

        chooseFromMenu(of: "demo-tool", "Favorite Tool")
        app.typeKey("2", modifierFlags: .command)
        XCTAssertTrue(tile("demo-tool").waitForExistence(timeout: 5), "⌘2 shows favorites.")
        app.typeKey("3", modifierFlags: .command)
        XCTAssertTrue(app.staticTexts["No recently used tools yet"].waitForExistence(timeout: 5), "Copying is not a launch.")
        app.typeKey("1", modifierFlags: .command)
        chooseFromMenu(of: "demo-tool", "Hide Tool")
        XCTAssertTrue(tile("demo-tool").waitForNonExistence(timeout: 5))
        sidebar("Hidden").click()
        chooseFromMenu(of: "demo-tool", "Unhide Tool")
        app.typeKey("1", modifierFlags: .command)

        deleteTool("demo-tool")
    }

    func testMissingExecutableIsBlockedAndOffersTheEditor() throws {
        launch(["-TermiPad.language", "en"])
        addTool(name: "gone", path: "/nonexistent/gone", command: "gone")
        tile("gone").click()
        let edit = onScreenButton("Edit Tool")
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        snapshot("blocked-launch")
        edit.click()
        XCTAssertTrue(app.buttons["tool-edit-cancel"].waitForExistence(timeout: 5))
        app.buttons["tool-edit-cancel"].click()
    }

    func testDiscoverReviewAndAccept() throws {
        // A folder of its own, so the result does not depend on what this Mac has installed.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in ["aaa-first", "aab-second"] {
            let file = folder.appendingPathComponent(name)
            try "#!/bin/sh\n".write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        }
        launch(["-TermiPad.language", "en", "-TermiPad.showIgnoredCandidates", "YES"], environment: ["PATH": folder.path])

        app.typeKey("d", modifierFlags: [.command, .shift])
        dismissMessage(timeout: 30)
        app.descendants(matching: .any)["toolbar-search-button"].firstMatch.click()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5), "The magnifier opens a search field.")
        search.typeText("aaa-first")
        XCTAssertTrue(app.staticTexts["aaa-first"].waitForExistence(timeout: 5))
        snapshot("inbox")
        onScreenButton("Ignore").click()
        onScreenButton("Restore").click()
        onScreenButton("Accept").click()
        XCTAssertTrue(onScreenButton("Accept", timeout: 0).waitForNonExistence(timeout: 5))
        app.typeKey("1", modifierFlags: .command)
        XCTAssertTrue(tile("aaa-first").waitForExistence(timeout: 5))
    }

    func testMenuActionOpensTheWindowAgain() throws {
        launch(["-TermiPad.language", "en"])
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(app.windows.firstMatch.waitForNonExistence(timeout: 5))
        app.menuBars.menuBarItems["Tools"].click()
        app.menuBars.menuBarItems["Tools"].menuItems["Add Manually"].click()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 5), "A menu action reopens a closed window.")
        XCTAssertTrue(app.sheets.textFields.firstMatch.waitForExistence(timeout: 5), "The chosen action still runs.")
    }

    func testLanguageAndAppearanceSwitchAtOnce() throws {
        launch()
        let language = app.descendants(matching: .any)["language-segmented-control"].firstMatch
        XCTAssertTrue(language.waitForExistence(timeout: 5))
        let wasChinese = sidebar("所有工具").exists
        defer { language.radioButtons[wasChinese ? "中文" : "EN"].click() }
        language.radioButtons["EN"].click()
        XCTAssertTrue(sidebar("All Tools").waitForExistence(timeout: 5))
        language.radioButtons["中文"].click()
        XCTAssertTrue(sidebar("所有工具").waitForExistence(timeout: 5))
        language.radioButtons["EN"].click()
        XCTAssertTrue(sidebar("All Tools").waitForExistence(timeout: 5))

        // The appearance menu lists the three choices; in English they are System, Light and Dark.
        let appearance = app.descendants(matching: .any)["appearance-toolbar-menu"].firstMatch
        func choose(_ title: String) {
            appearance.click()
            app.menuItems[title].firstMatch.click()
        }
        defer { choose("System") }
        choose("Light")
        snapshot("light")
        choose("Dark")
        snapshot("dark")
    }

    func testRemoteTerminalRunsACommand() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        // An empty ZDOTDIR keeps the test out of the user's shell history.
        launch(["-TermiPad.language", "en"], environment: ["ZDOTDIR": home.path])
        app.descendants(matching: .any)["sidebar-remote-terminals"].firstMatch.click()
        app.buttons["remote-terminal-new"].click()
        sleep(2)
        app.typeText("exit 3\n")
        let tab = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'exit 3'")).firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "Typing goes to the new terminal at once.")
        snapshot("remote-terminal")
    }

    func testBackupRoundTripAndDiagnostics() throws {
        let folder = try makeFolder()
        launch(["-TermiPad.language", "en"])
        addTool(name: "kept-tool", path: "", command: "echo kept")

        openSettings()
        app.buttons["settings-export-backup"].click()
        choose(folder)
        dismissMessage()
        let backup = try XCTUnwrap(try jsonFiles(in: folder).first, "The backup was written.")
        XCTAssertTrue(try String(contentsOf: backup, encoding: .utf8).contains("echo kept"))

        app.buttons["settings-export-diagnostics"].click()
        choose(folder)
        dismissMessage()
        let report = try XCTUnwrap(try jsonFiles(in: folder).first { $0 != backup }, "The diagnostic package was written.")
        XCTAssertFalse(try String(contentsOf: report, encoding: .utf8).contains("kept"), "Diagnostics never name a tool.")
        app.buttons["Clear Local Diagnostics"].click()
        dismissMessage()
        snapshot("settings-data")

        app.typeKey("1", modifierFlags: .command)
        deleteTool("kept-tool")
        openSettings()
        app.buttons["Import Backup"].click()
        choose(backup)
        let merge = onScreenButton("Merge & Restore")
        XCTAssertTrue(merge.waitForExistence(timeout: 5), "Importing shows a preview first.")
        snapshot("restore-preview")
        merge.click()
        dismissMessage()
        app.typeKey("1", modifierFlags: .command)
        XCTAssertTrue(tile("kept-tool").waitForExistence(timeout: 5))
    }

    func testWorkingDirectoryAndCustomIcon() throws {
        let folder = try makeFolder()
        let icon = folder.appendingPathComponent("icon.tiff")
        let image = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { NSColor.systemRed.setFill(); $0.fill(); return true }
        try XCTUnwrap(image.tiffRepresentation).write(to: icon)
        launch(["-TermiPad.language", "en"])
        addTool(name: "here", path: "", command: "pwd")

        openEditor(of: "here")
        app.buttons["tool-choose-working-directory"].click()
        choose(folder, selectingFolder: true)
        dismissMessage()
        // Clear of the footer, which would take the click.
        app.sheets.scrollViews.firstMatch.scroll(byDeltaX: 0, deltaY: -250)
        app.buttons["tool-replace-custom-icon"].click()
        choose(icon)
        dismissMessage()
        snapshot("directory-and-icon")
        app.sheets.buttons["Done"].click()
        sleep(1)
        tile("here").click()
        dismissMessage()
        let command = NSPasteboard.general.string(forType: .string) ?? ""
        XCTAssertTrue(command.hasPrefix("cd ") && command.contains(folder.lastPathComponent) && command.hasSuffix("pwd"), command)
        snapshot("custom-icon")
        // Deleting the tool also deletes the copied image.
        deleteTool("here")
    }

    func testWorkbenchRunsAnApprovedTask() throws {
        let folder = try makeFolder()
        try """
        // swift-tools-version:5.9
        import PackageDescription
        let package = Package(name: "Demo", targets: [.target(name: "Demo")])
        """.write(to: folder.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
        let sources = folder.appendingPathComponent("Sources/Demo")
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        try "let demo = 1\n".write(to: sources.appendingPathComponent("Demo.swift"), atomically: true, encoding: .utf8)
        launch(["-TermiPad.language", "en"])

        app.descendants(matching: .any)["sidebar-task-workbench"].firstMatch.click()
        app.buttons["Choose Project Folder"].click()
        choose(folder, selectingFolder: true)
        XCTAssertTrue(app.staticTexts[folder.lastPathComponent].firstMatch.waitForExistence(timeout: 5))
        app.popUpButtons.matching(NSPredicate(format: "value BEGINSWITH 'Run the project'")).firstMatch.click()
        app.menuItems["Read-only inspect the Swift Package description, no file modification."].click()
        app.buttons["Create Task Proposal"].click()
        let approve = app.buttons["Approve by Local Policy"].firstMatch
        XCTAssertTrue(approve.waitForExistence(timeout: 5))
        approve.click()
        XCTAssertTrue(
            app.buttons["Start Local Task"].waitForNonExistence(timeout: 2) || !app.buttons["Start Local Task"].exists,
            "Without an open review window nothing is approved."
        )
        snapshot("workbench-rejected")
        app.buttons["Open 15-Minute Local Review Window"].click()
        app.buttons["Create Task Proposal"].click()
        XCTAssertTrue(approve.waitForExistence(timeout: 5))
        approve.click()
        let start = app.buttons["Start Local Task"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.click()
        let done = app.staticTexts.matching(NSPredicate(format: "value CONTAINS[c] 'succeeded' OR value CONTAINS[c] 'completed'")).firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 40), app.debugDescription)
        snapshot("workbench-done")
    }

    // MARK: - Helpers

    /// Outside the test runner's container, which macOS does not let other apps open.
    private func makeFolder() throws -> URL {
        let parent = URL(fileURLWithPath: "/private/tmp/termipad-ui-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: parent) }
        let folder = parent.appendingPathComponent("project")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func jsonFiles(in folder: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
    }

    private func openSettings() {
        app.descendants(matching: .any)["sidebar-settings"].firstMatch.click()
        XCTAssertTrue(app.buttons["settings-export-backup"].waitForExistence(timeout: 5))
        for _ in 0..<6 { app.scrollViews.containing(.button, identifier: "settings-export-backup").firstMatch.scroll(byDeltaX: 0, deltaY: -600) }
    }

    /// Answers an open or save panel with a path typed into its "Go to Folder" field. A folder to open must be
    /// selected in its parent; a folder to save into is entered.
    private func choose(_ url: URL, selectingFolder: Bool = false) {
        let confirm = onScreenButton("OKButton", timeout: 20)
        XCTAssertTrue(confirm.waitForExistence(timeout: 20), "The panel opens.")
        app.typeKey("g", modifierFlags: [.command, .shift])
        sleep(1)
        app.typeText((selectingFolder ? url.deletingLastPathComponent() : url).path + "\n")
        sleep(1)
        if selectingFolder {
            // Into the next column, where the folder is the only entry.
            app.typeKey(.rightArrow, modifierFlags: [])
            sleep(1)
        }
        XCTAssertTrue(confirm.isEnabled, "\(url.lastPathComponent) is selected.")
        // A click rather than Return, which goes astray when another app takes the keyboard.
        confirm.click()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5), "The panel closes.")
    }

    private func deleteTool(_ name: String) {
        openEditor(of: name)
        // To the very end: just above it the button counts as hittable while the footer still covers it.
        for _ in 0..<6 { app.sheets.scrollViews.firstMatch.scroll(byDeltaX: 0, deltaY: -600) }
        app.sheets.buttons["Delete Tool"].click()
        XCTAssertTrue(tile(name).waitForNonExistence(timeout: 5))
    }

    private func launch(_ arguments: [String] = [], environment: [String: String] = [:]) {
        app = XCUIApplication(bundleIdentifier: "com.termipad.app")
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-TermiPad.terminalTarget", "仅复制命令"] + arguments
        app.launchEnvironment = environment
        app.launchEnvironment["TERMIPAD_UI_TEST_MODE"] = "1"
        app.launch()
        let finish = app.buttons["onboarding-finish"]
        XCTAssertTrue(finish.waitForExistence(timeout: 15))
        finish.click()
        XCTAssertTrue(finish.waitForNonExistence(timeout: 5))
    }

    private func addTool(name: String, path: String, command: String) {
        app.typeKey("n", modifierFlags: [.command, .shift])
        let fields = app.sheets.textFields
        XCTAssertTrue(fields.firstMatch.waitForExistence(timeout: 5), "⇧⌘N adds a tool.")
        for (index, value) in [name, path, command].enumerated() where !value.isEmpty {
            fields.element(boundBy: index).click()
            fields.element(boundBy: index).typeText(value)
        }
        app.sheets.buttons["Add"].click()
        XCTAssertTrue(tile(name).waitForExistence(timeout: 5))
    }

    private func tile(_ name: String) -> XCUIElement {
        app.buttons["tool-tile-\(name)"].firstMatch
    }

    private func sidebar(_ title: String) -> XCUIElement {
        app.outlines.staticTexts[title].firstMatch
    }

    private func openEditor(of name: String) {
        chooseFromMenu(of: name, "Edit Tool")
        XCTAssertTrue(app.buttons["tool-edit-cancel"].waitForExistence(timeout: 5))
    }

    private func chooseFromMenu(of name: String, _ title: String) {
        XCTAssertTrue(tile(name).waitForExistence(timeout: 5))
        tile(name).rightClick()
        let item = app.menuItems[title].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "The tile's menu offers \(title).")
        item.click()
    }

    /// A button in a window, sheet or dialog. Macs with a Touch Bar (including the virtual one on GitHub's
    /// runners) mirror some buttons there, and `app.buttons[...]` can pick the Touch Bar copy, which cannot be
    /// clicked. Waits up to `timeout` for one of the on-screen copies to appear.
    private func onScreenButton(_ key: String, timeout: TimeInterval = 5) -> XCUIElement {
        let candidates = [app.windows, app.dialogs, app.sheets].map { $0.buttons[key].firstMatch }
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let found = candidates.first(where: { $0.exists }) { return found }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        } while Date() < deadline
        return candidates[0]
    }

    private func replaceText(of field: XCUIElement, with text: String) {
        field.click()
        field.typeKey("a", modifierFlags: .command)
        field.typeText(text)
    }

    private func dismissMessage(timeout: TimeInterval = 5) {
        let ok = onScreenButton("OK", timeout: timeout)
        XCTAssertTrue(ok.waitForExistence(timeout: timeout))
        ok.click()
        XCTAssertTrue(ok.waitForNonExistence(timeout: 5))
    }

    private func snapshot(_ name: String) {
        guard app.windows.firstMatch.exists else { return }
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = "mac-full-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
