import AppIntents
import Foundation

/// Opens ClipShelf on the clip picker. It is compiled into both the app and the
/// Control Center extension: iOS runs this intent inside the app, so the app must
/// know the type, or the button does nothing.
struct OpenCopiedClipsIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Copied Clips"
    static var description = IntentDescription("Opens ClipShelf so you can choose a copied clip.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        ClipPickerRequest.request()
        return .result()
    }
}

/// A one-shot request left in the shared App Group for the app to pick up.
enum ClipPickerRequest {
    private static let key = "clipPickerRequested"

    private static var defaults: UserDefaults {
        let group = SharedContainer.resolve().groupID
        return group.flatMap { UserDefaults(suiteName: $0) } ?? .standard
    }

    static func request() {
        defaults.set(true, forKey: key)
    }

    /// Returns true once per request, then clears it.
    static func takePending() -> Bool {
        let store = defaults
        guard store.bool(forKey: key) else { return false }
        store.set(false, forKey: key)
        return true
    }
}
