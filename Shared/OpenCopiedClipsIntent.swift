import AppIntents
import Foundation
import UIKit

/// One logged clip, offered as a choice to the user.
struct ClipEntity: AppEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Clip")
    static var defaultQuery = ClipQuery()

    let id: UUID
    let text: String
    let createdAt: Date

    var displayRepresentation: DisplayRepresentation {
        let flat = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: " ")
        return DisplayRepresentation(title: "\(String(flat.prefix(80)))")
    }
}

struct ClipQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [ClipEntity] {
        ClipLibrary.recent().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [ClipEntity] {
        ClipLibrary.recent()
    }
}

/// Reads the shared log without the app running.
enum ClipLibrary {
    /// Favourites first, then newest, capped so the menu stays short.
    static func recent(limit: Int = 50) -> [ClipEntity] {
        let store = ClipStore(directory: SharedContainer.resolve().directory)
        return store.load().ordered.prefix(limit).map {
            ClipEntity(id: $0.id, text: $0.text, createdAt: $0.createdAt)
        }
    }
}

/// Shows a menu of clips over whatever app is on screen, then copies the choice.
/// Runs without opening ClipShelf.
struct CopyClipIntent: AppIntent {
    static var title: LocalizedStringResource = "Copy a Clip"
    static var description = IntentDescription("Shows your copied clips and copies the one you choose.")
    static var openAppWhenRun: Bool = false

    /// Left empty on purpose: the menu of clips is the parameter's choice list.
    @Parameter(title: "Clip")
    var clip: ClipEntity?

    @MainActor
    func perform() async throws -> some IntentResult {
        let clips = ClipLibrary.recent()
        guard !clips.isEmpty else { return .result() }
        let chosen = try await $clip.requestDisambiguation(among: clips, dialog: "Choose a clip to copy")
        UIPasteboard.general.string = chosen.text
        return .result()
    }
}

/// Copies the newest clip (favourites first) with no menu. Used by the Control
/// Center button, which runs without opening the app.
struct CopyNewestClipIntent: AppIntent {
    static var title: LocalizedStringResource = "Copy Newest Clip"
    static var description = IntentDescription("Copies your most recent ClipShelf clip.")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let newest = ClipLibrary.recent(limit: 1).first else { return .result() }
        UIPasteboard.general.string = newest.text
        return .result()
    }
}
