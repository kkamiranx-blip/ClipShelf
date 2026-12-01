import Foundation

/// Reads and writes the log as one JSON file. The app and the keyboard each
/// create their own `ClipStore` on the same file, so every change is
/// load -> modify -> atomic save rather than trusting an in-memory copy.
final class ClipStore {
    static let fileName = "history.json"

    let fileURL: URL
    /// Set when the most recent save failed, so the UI can say so.
    private(set) var lastSaveError: Error?

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    convenience init(directory: URL) {
        self.init(fileURL: directory.appendingPathComponent(ClipStore.fileName))
    }

    /// Returns the saved log, or an empty one if there is no file yet.
    /// A file that will not decode is moved aside, never overwritten.
    func load() -> ClipHistory {
        guard let data = try? Data(contentsOf: fileURL) else { return ClipHistory() }
        do {
            return try JSONDecoder().decode(ClipHistory.self, from: data)
        } catch {
            quarantineUnreadableFile()
            return ClipHistory()
        }
    }

    func save(_ history: ClipHistory) throws {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try JSONEncoder().encode(history)
            try data.write(to: fileURL, options: .atomic)
            lastSaveError = nil
        } catch {
            lastSaveError = error
            throw error
        }
    }

    /// Applies `body` to the latest saved log and writes it back if it changed.
    /// Returns the resulting log; check `lastSaveError` to learn whether it reached disk.
    @discardableResult
    func mutate(_ body: (inout ClipHistory) -> Void) -> ClipHistory {
        var history = load()
        let before = history
        body(&history)
        if history != before {
            try? save(history)
        }
        return history
    }

    private func quarantineUnreadableFile() {
        let stamp = Int(Date().timeIntervalSince1970)
        let target = fileURL.deletingLastPathComponent()
            .appendingPathComponent("history.unreadable-\(stamp).json")
        try? FileManager.default.moveItem(at: fileURL, to: target)
    }
}
