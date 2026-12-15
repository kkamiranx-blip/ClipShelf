// Custom KB. Author: Kamal Ahmed.
import AppIntents
import UIKit

/// A Shortcuts action: "Log Clipboard to Custom KB". Bind it to Back Tap or an
/// NFC tag to save whatever is on the clipboard at that moment.
///
/// `openAppWhenRun = false` tries to run without surfacing the app. If iOS
/// refuses the clipboard read off-screen, flip this to true (the app then
/// opens for a moment and logs on becoming active).
struct LogClipboardIntent: AppIntent {
    static var title: LocalizedStringResource = "Log Clipboard to Custom KB"
    static var description = IntentDescription("Saves the current clipboard contents to your Custom KB history.")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let pasteboard = UIPasteboard.general
        var text: String?
        if pasteboard.hasStrings {
            text = pasteboard.string
        } else if pasteboard.hasURLs {
            text = pasteboard.url?.absoluteString
        }

        guard let text = text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .result(dialog: "Nothing on the clipboard to log.")
        }

        let store = ClipStore(directory: SharedContainer.resolve().directory)
        var saved = false
        store.mutate {
            saved = $0.add(text)
            $0.markSeen(changeCount: pasteboard.changeCount)
        }
        return .result(dialog: saved ? "Logged to Custom KB." : "Already in Custom KB.")
    }
}

struct ClipShelfShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogClipboardIntent(),
            phrases: [
                "Log clipboard to \(.applicationName)",
                "Save clipboard to \(.applicationName)",
            ],
            shortTitle: "Log Clipboard",
            systemImageName: "doc.on.clipboard"
        )
    }
}
