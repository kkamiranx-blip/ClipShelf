// Custom KB. Author: Kamal Ahmed.
import Foundation

/// One logged copy.
struct ClipItem: Codable, Identifiable, Equatable {
    var id: UUID
    var text: String
    var createdAt: Date
    var pinned: Bool
    /// Saved snippets never expire. Optional so older history files still decode.
    var snippet: Bool?

    var isSnippet: Bool { snippet ?? false }

    init(id: UUID = UUID(), text: String, createdAt: Date = Date(), pinned: Bool = false) {
        self.id = id
        self.text = text
        self.createdAt = createdAt
        self.pinned = pinned
    }
}

/// A small, cheap-to-decode snapshot the keyboard reads instead of the whole
/// history, so opening the keyboard never decodes a large file. It carries the
/// visible items (full text, so they can be inserted) plus the change count, so
/// the keyboard can tell whether a new copy needs logging without a full load.
/// One row in the digest. Its `text` may be shortened to keep the keyboard's
/// memory tiny; when `truncated` is true the full text still lives in the
/// history file and is fetched only if that row is tapped.
struct ClipDigestEntry: Codable, Equatable {
    var id: UUID
    var text: String
    var createdAt: Date
    var pinned: Bool
    var isURL: Bool
    var truncated: Bool
    var snippet: Bool?
}

struct ClipDigest: Codable, Equatable {
    var lastSeenChangeCount: Int?
    var items: [ClipDigestEntry]

    init(lastSeenChangeCount: Int? = nil, items: [ClipDigestEntry] = []) {
        self.lastSeenChangeCount = lastSeenChangeCount
        self.items = items
    }
}

extension ClipHistory {
    /// Chars kept per entry in the digest. The keyboard only previews ~240,
    /// and a tapped long entry fetches its full text, so this bounds the
    /// keyboard's resident memory no matter how large individual clips are.
    static let digestTextCap = 2000

    /// The newest `limit` items (pinned first) as light entries for the keyboard.
    func digest(limit: Int, textCap: Int = ClipHistory.digestTextCap) -> ClipDigest {
        let entries = ordered.prefix(limit).map { item -> ClipDigestEntry in
            let truncated = item.text.count > textCap
            let text = truncated ? String(item.text.prefix(textCap)) : item.text
            return ClipDigestEntry(id: item.id, text: text, createdAt: item.createdAt,
                                   pinned: item.pinned, isURL: item.looksLikeURL, truncated: truncated,
                                   snippet: item.isSnippet)
        }
        return ClipDigest(lastSeenChangeCount: lastSeenChangeCount, items: Array(entries))
    }
}

extension ClipItem {
    /// A single bare http(s) link, used to tag entries in the list.
    var looksLikeURL: Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !t.contains(" "), !t.contains("\n") else { return false }
        return t.hasPrefix("http://") || t.hasPrefix("https://")
    }
}

/// The whole log plus its settings. Pure value type: no file or UI access,
/// so every rule in here is covered by unit tests.
///
/// `items` is kept newest-first. Pinned items never get trimmed.
struct ClipHistory: Codable, Equatable {
    static let defaultMaxItems = 200
    static let maxItemsRange = 10...2000
    /// Longer copies are skipped so the keyboard extension stays inside its memory budget.
    static let maxTextLength = 100_000

    var items: [ClipItem]
    var maxItems: Int
    /// `UIPasteboard.changeCount` at the last capture, so the same copy is not read twice.
    var lastSeenChangeCount: Int?

    init(items: [ClipItem] = [], maxItems: Int = ClipHistory.defaultMaxItems, lastSeenChangeCount: Int? = nil) {
        self.items = items
        self.maxItems = ClipHistory.clamp(maxItems)
        self.lastSeenChangeCount = lastSeenChangeCount
    }

    private enum CodingKeys: String, CodingKey {
        case items, maxItems, lastSeenChangeCount
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        items = try values.decodeIfPresent([ClipItem].self, forKey: .items) ?? []
        maxItems = ClipHistory.clamp(try values.decodeIfPresent(Int.self, forKey: .maxItems) ?? ClipHistory.defaultMaxItems)
        lastSeenChangeCount = try values.decodeIfPresent(Int.self, forKey: .lastSeenChangeCount)
    }

    private static func clamp(_ value: Int) -> Int {
        min(max(value, maxItemsRange.lowerBound), maxItemsRange.upperBound)
    }

    // MARK: Reading

    var pinnedItems: [ClipItem] { items.filter { $0.pinned } }
    var recentItems: [ClipItem] { items.filter { !$0.pinned } }
    /// Pinned first, then everything else, each newest-first.
    var ordered: [ClipItem] { pinnedItems + recentItems }

    func search(_ query: String) -> [ClipItem] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return ordered }
        return ordered.filter {
            $0.text.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    // MARK: Writing

    /// Logs a copy. Returns false when nothing was stored (blank or oversized text).
    /// Copying something already in the log moves it to the top instead of duplicating it.
    @discardableResult
    mutating func add(_ text: String, now: Date = Date()) -> Bool {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        guard text.count <= ClipHistory.maxTextLength else { return false }

        if let index = items.firstIndex(where: { $0.text == text }) {
            var existing = items.remove(at: index)
            existing.createdAt = now
            items.insert(existing, at: 0)
        } else {
            items.insert(ClipItem(text: text, createdAt: now), at: 0)
            trim()
        }
        return true
    }

    func needsCapture(changeCount: Int) -> Bool {
        lastSeenChangeCount != changeCount
    }

    mutating func markSeen(changeCount: Int) {
        lastSeenChangeCount = changeCount
    }

    /// Records what the pasteboard held at `changeCount`. A nil `text` (nothing
    /// readable, or the read was refused) still marks the change as seen.
    @discardableResult
    mutating func capture(text: String?, changeCount: Int, now: Date = Date()) -> Bool {
        guard needsCapture(changeCount: changeCount) else { return false }
        lastSeenChangeCount = changeCount
        guard let text = text else { return false }
        return add(text, now: now)
    }

    mutating func toggleSnippet(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].snippet = !items[index].isSnippet
    }

    mutating func togglePin(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].pinned.toggle()
        trim()
    }

    mutating func remove(id: UUID) {
        items.removeAll { $0.id == id }
    }

    /// Replaces an item's text. Returns false for a blank replacement or unknown id.
    @discardableResult
    mutating func update(id: UUID, text: String) -> Bool {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              text.count <= ClipHistory.maxTextLength,
              let index = items.firstIndex(where: { $0.id == id }) else { return false }
        items[index].text = text
        // Editing into the text of another entry would leave two identical rows.
        items.removeAll { $0.text == text && $0.id != id }
        return true
    }

    /// Clears ordinary history. Favourites and snippets are kept.
    mutating func clearUnpinned() {
        items.removeAll { !$0.pinned && !$0.isSnippet }
    }

    mutating func setMaxItems(_ value: Int) {
        maxItems = ClipHistory.clamp(value)
        trim()
    }

    /// Drops the oldest ordinary items beyond `maxItems`. Favourites and snippets never expire.
    private mutating func trim() {
        var unpinnedSeen = 0
        items.removeAll { item in
            guard !item.pinned, !item.isSnippet else { return false }
            unpinnedSeen += 1
            return unpinnedSeen > maxItems
        }
    }
}
