import SwiftUI

struct TermiPadMenuCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    @AppStorage("TermiPad.language") private var languageRawValue = AppLanguage.defaultLanguage.rawValue

    private var language: AppLanguage {
        AppLanguage(rawValue: languageRawValue) ?? .defaultLanguage
    }

    var body: some Commands {
        CommandMenu(AppCopy.text("toolsMenu", language: language)) {
            Button(AppCopy.text("openLibrary", language: language)) {
                TermiPadAppAction.openLibrary.perform(openWindow: openWindow)
            }
            .keyboardShortcut("1", modifiers: [.command])

            Button(AppCopy.text("showFavorites", language: language)) {
                TermiPadAppAction.showFavorites.perform(openWindow: openWindow)
            }
            .keyboardShortcut("2", modifiers: [.command])

            Button(AppCopy.text("showRecent", language: language)) {
                TermiPadAppAction.showRecent.perform(openWindow: openWindow)
            }
            .keyboardShortcut("3", modifiers: [.command])

            Divider()

            Button(AppCopy.text("discover", language: language)) {
                TermiPadAppAction.discoverTools.perform(openWindow: openWindow)
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])

            Button(AppCopy.text("addTool", language: language)) {
                TermiPadAppAction.addManualTool.perform(openWindow: openWindow)
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
        }
    }
}

struct TermiPadMenuBarExtra: Scene {
    @Environment(\.openWindow) private var openWindow
    @AppStorage("TermiPad.language") private var languageRawValue = AppLanguage.defaultLanguage.rawValue

    private var language: AppLanguage {
        AppLanguage(rawValue: languageRawValue) ?? .defaultLanguage
    }

    var body: some Scene {
        MenuBarExtra("TermiPad", systemImage: "terminal") {
            Button(AppCopy.text("openLibrary", language: language)) {
                TermiPadAppAction.openLibrary.perform(openWindow: openWindow)
            }
            Button(AppCopy.text("showFavorites", language: language)) {
                TermiPadAppAction.showFavorites.perform(openWindow: openWindow)
            }
            Button(AppCopy.text("showRecent", language: language)) {
                TermiPadAppAction.showRecent.perform(openWindow: openWindow)
            }

            Divider()

            Button(AppCopy.text("discover", language: language)) {
                TermiPadAppAction.discoverTools.perform(openWindow: openWindow)
            }
            Button(AppCopy.text("addTool", language: language)) {
                TermiPadAppAction.addManualTool.perform(openWindow: openWindow)
            }

            Divider()

            SettingsLink {
                Label(AppCopy.text("settings", language: language), systemImage: "gearshape")
            }
        }
        .menuBarExtraStyle(.menu)
    }
}
