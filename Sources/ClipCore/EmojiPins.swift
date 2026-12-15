// Custom KB. Author: Kamal Ahmed.
import Foundation

/// The user's fixed emoji for the keyboard's emoji bar. Kept beside the clip log,
/// so the app and the keyboard share one list when they share a folder.
enum EmojiPins {
    static let fileName = "pinned-emoji.json"
    static let limit = 24

    static func load(from directory: URL) -> [String] {
        let url = directory.appendingPathComponent(fileName)
        guard let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return list
    }

    static func save(_ emoji: [String], to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(Array(emoji.prefix(limit))) else { return }
        try? data.write(to: directory.appendingPathComponent(fileName), options: .atomic)
    }

    /// Splits typed text into single emoji, dropping repeats and anything that is not an emoji.
    static func parse(_ text: String, limit: Int = EmojiPins.limit) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for character in text {
            let scalars = character.unicodeScalars
            guard let first = scalars.first else { continue }
            // Plain digits and symbols like # count as emoji bases, so those need a second scalar.
            let isEmoji = first.properties.isEmojiPresentation
                || (first.properties.isEmoji && scalars.count > 1)
            let one = String(character)
            if isEmoji && seen.insert(one).inserted { out.append(one) }
        }
        return limit >= out.count ? out : Array(out.prefix(limit))
    }
}
