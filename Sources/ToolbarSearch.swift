import AppKit
import SwiftUI

/// How wide the open search field may be in the toolbar: it takes only the room the title and the other controls
/// leave, so it never pushes them into the overflow menu. `nil` when there is too little room; the field then opens
/// above the page instead.
enum ToolbarSearchLayout {
    /// Page width the title, Discover, Add, the magnifier, the language switch and the appearance menu need.
    static let fixedControlsWidth: CGFloat = 470
    static let widest: CGFloat = 220
    static let narrowest: CGFloat = 110

    static func fieldWidth(detailWidth: CGFloat) -> CGFloat? {
        // The open field takes the magnifier's place, about 36 points.
        let room = detailWidth - fixedControlsWidth + 36
        guard room >= narrowest else { return nil }
        return min(widest, room)
    }
}

/// A magnifier button in the toolbar that opens into a native search field, and closes again when the field is left
/// empty. Command-F opens it.
struct ToolbarSearch: View {
    @Binding var text: String
    @Binding var isOpen: Bool
    let prompt: String
    let fieldWidth: CGFloat?

    var body: some View {
        if let fieldWidth, isOpen || !text.isEmpty {
            NativeSearchField(text: $text, prompt: prompt) {
                if text.isEmpty { isOpen = false }
            }
            .frame(width: fieldWidth)
        } else {
            Button { isOpen.toggle() } label: {
                Label(prompt, systemImage: "magnifyingglass")
            }
            .keyboardShortcut("f", modifiers: .command)
            .help(prompt)
            .accessibilityIdentifier("toolbar-search-button")
        }
    }
}

/// NSSearchField, focused as soon as it appears.
struct NativeSearchField: NSViewRepresentable {
    @Binding var text: String
    let prompt: String
    let onEndEditing: () -> Void

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.sendsSearchStringImmediately = true
        field.delegate = context.coordinator
        field.setAccessibilityIdentifier("toolbar-search-field")
        DispatchQueue.main.async { field.window?.makeFirstResponder(field) }
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        context.coordinator.parent = self
        field.placeholderString = prompt
        if field.stringValue != text { field.stringValue = text }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: NativeSearchField

        init(parent: NativeSearchField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField else { return }
            parent.text = field.stringValue
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            parent.onEndEditing()
        }
    }
}
