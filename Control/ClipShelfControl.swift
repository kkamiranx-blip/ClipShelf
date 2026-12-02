import AppIntents
import SwiftUI
import WidgetKit

/// Opens ClipShelf on its list of copied clips. iOS runs this from Control Center
/// and brings the app to the front, where the history list is the first screen.
struct OpenCopiedClipsIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Copied Clips"
    static var description = IntentDescription("Opens ClipShelf on your copied clips.")
    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        .result()
    }
}

/// The Control Center button itself.
struct CopiedClipsControl: ControlWidget {
    static let kind = "app.clipshelf.control.copied-clips"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: OpenCopiedClipsIntent()) {
                Label("Copied Clips", systemImage: "doc.on.clipboard")
            }
        }
        .displayName("ClipShelf")
        .description("Open your copied clips.")
    }
}

@main
struct ClipShelfControlBundle: WidgetBundle {
    var body: some Widget {
        CopiedClipsControl()
    }
}
