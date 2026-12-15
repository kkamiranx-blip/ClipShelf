// Custom KB. Author: Kamal Ahmed.
import SwiftUI
import UIKit

@main
struct ClipShelfApp: App {
    @StateObject private var model = HistoryModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            HistoryView()
                .environmentObject(model)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                model.refresh()
            }
        }
    }
}

/// Owns the log for the app's screens. Every change goes through `ClipStore`
/// so the keyboard sees it the next time it opens.
@MainActor
final class HistoryModel: ObservableObject {
    private static let captureOnOpenKey = "captureOnOpen"

    @Published private(set) var history = ClipHistory()
    @Published var toast: String?
    @Published var captureOnOpen: Bool {
        didSet { UserDefaults.standard.set(captureOnOpen, forKey: Self.captureOnOpenKey) }
    }

    let location: SharedContainer.Location
    private let store: ClipStore

    init() {
        let location = SharedContainer.resolve()
        self.location = location
        self.store = ClipStore(directory: location.directory)
        if UserDefaults.standard.object(forKey: Self.captureOnOpenKey) == nil {
            self.captureOnOpen = true
        } else {
            self.captureOnOpen = UserDefaults.standard.bool(forKey: Self.captureOnOpenKey)
        }
        self.history = store.load()
    }

    /// Reloads from disk and, if enabled, logs whatever is on the clipboard.
    /// iOS may ask "Allow Paste" here unless Settings › Custom KB ›
    /// Paste from Other Apps is set to Allow.
    func refresh() {
        let saved = store.load()
        let pasteboard = UIPasteboard.general
        let changeCount = pasteboard.changeCount
        guard captureOnOpen, saved.needsCapture(changeCount: changeCount) else {
            history = saved
            return
        }
        var text: String?
        if pasteboard.hasStrings {
            text = pasteboard.string
        } else if pasteboard.hasURLs {
            text = pasteboard.url?.absoluteString
        }
        apply { $0.capture(text: text, changeCount: changeCount) }
    }

    func copy(_ item: ClipItem) {
        UIPasteboard.general.string = item.text
        UISelectionFeedbackGenerator().selectionChanged()
        let changeCount = UIPasteboard.general.changeCount
        apply { $0.markSeen(changeCount: changeCount) }
        toast = "Copied"
    }

    func toggleSnippet(_ item: ClipItem) {
        apply { $0.toggleSnippet(id: item.id) }
    }

    func togglePin(_ item: ClipItem) {
        apply { $0.togglePin(id: item.id) }
    }

    func delete(_ item: ClipItem) {
        apply { $0.remove(id: item.id) }
    }

    func update(_ item: ClipItem, text: String) {
        var accepted = false
        apply { accepted = $0.update(id: item.id, text: text) }
        if !accepted && store.lastSaveError == nil {
            toast = "Couldn't save that edit. It may be too long."
        }
    }

    func clearUnpinned() {
        apply { $0.clearUnpinned() }
    }

    func setMaxItems(_ value: Int) {
        apply { $0.setMaxItems(value) }
    }

    private func apply(_ change: (inout ClipHistory) -> Void) {
        history = store.mutate(change)
        if store.lastSaveError != nil {
            toast = "Couldn't save. Storage may be full."
        }
    }
}
