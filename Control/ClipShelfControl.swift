import AppIntents
import SwiftUI
import WidgetKit

/// The Control Center button itself.
struct CopiedClipsControl: ControlWidget {
    static let kind = "app.clipshelf.control.copied-clips"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: CopyNewestClipIntent()) {
                Label("Copy Newest Clip", systemImage: "doc.on.clipboard")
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
