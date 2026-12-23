import Foundation

/// Text that reaches the screen as a String, such as errors and reasons sent by the Mac. Follows the app's language
/// in iOS; text without a translation is shown as it is.
func localized(_ text: String) -> String {
    let translation = Bundle.main.localizedString(forKey: text, value: text, table: nil)
    guard translation == text else { return translation }
    // The Mac sends these sentences with a detail already filled in.
    for format in [
        "The target directory is missing files this task requires: %@. Register a project directory that contains these files.",
        "The task was rejected by local policy (%@)."
    ] {
        let parts = format.components(separatedBy: "%@")
        if text.hasPrefix(parts[0]), text.hasSuffix(parts[1]), text.count > parts[0].count + parts[1].count {
            let detail = text.dropFirst(parts[0].count).dropLast(parts[1].count)
            return String(format: Bundle.main.localizedString(forKey: format, value: format, table: nil), String(detail))
        }
    }
    return text
}
