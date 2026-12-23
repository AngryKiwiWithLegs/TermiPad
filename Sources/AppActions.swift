import AppKit
import SwiftUI

/// Used only for in-app navigation and notifications of existing actions; carries no tool names, commands, or other user content.
enum TermiPadAppAction: String {
    case openLibrary
    case showFavorites
    case showRecent
    case discoverTools
    case addManualTool
}

extension Notification.Name {
    static let termiPadAppAction = Notification.Name("TermiPad.appAction")
}

extension TermiPadAppAction {
    static let mainWindowID = "main"
    /// Chosen in a menu while no main window was open; the window that opens carries it out.
    @MainActor static var pending: TermiPadAppAction?

    @MainActor
    func perform(openWindow: OpenWindowAction) {
        let mainWindow = NSApp.windows.first {
            $0.contentMinSize.width >= TermiPadWorkspaceMetrics.minimumSize.width
                && ($0.isVisible || $0.isMiniaturized || NSApp.isHidden)
        }
        NSApp.activate(ignoringOtherApps: true)
        if let mainWindow {
            if mainWindow.isMiniaturized { mainWindow.deminiaturize(nil) }
            mainWindow.makeKeyAndOrderFront(nil)
            send()
        } else {
            Self.pending = self
            openWindow(id: Self.mainWindowID)
        }
    }

    func send() {
        NotificationCenter.default.post(
            name: .termiPadAppAction,
            object: nil,
            userInfo: ["action": rawValue]
        )
    }

    static func from(_ notification: Notification) -> TermiPadAppAction? {
        guard let rawValue = notification.userInfo?["action"] as? String else { return nil }
        return TermiPadAppAction(rawValue: rawValue)
    }
}
