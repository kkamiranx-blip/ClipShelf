// Custom KB. Author: Kamal Ahmed.
import Foundation

/// Reads and writes the log as one JSON file. The app and the keyboard each
/// create their own `ClipStore` on the same file, so every change is
/// load -> modify -> atomic save rather than trusting an in-memory copy.
final class ClipStore {
    static let fileName = "history.json"
    /// The compact snapshot the keyboard reads. Kept beside the history file.
    static let digestFileName = "recent.json"
    static let digestLimit = 80

    let fileURL: URL
    /// Set when the most recent save failed, so the UI can say so.
    private(set) var lastSaveError: Error?

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    convenience init(directory: URL) {
        self.init(fileURL: directory.appendingPathComponent(ClipStore.fileName))
    }

    var digestURL: URL {
        fileURL.deletingLastPathComponent().appendingPathComponent(ClipStore.digestFileName)
    }

    /// The keyboard's quick-open path: decode only the small digest. Falls back
    /// to the full history (and writes a digest) the first time, before any save.
    func loadDigest() -> ClipDigest {
        if let data = try? Data(contentsOf: digestURL),
           let digest = try? JSONDecoder().decode(ClipDigest.self, from: data) {
            return digest
        }
        let digest = load().digest(limit: ClipStore.digestLimit)
        writeDigest(digest)
        return digest
    }

    /// Full text of one item, for inserting a row whose digest text was truncated.
    func fullText(for id: UUID) -> String? {
        load().items.first { $0.id == id }?.text
    }

    private func writeDigest(_ digest: ClipDigest) {
        guard let data = try? JSONEncoder().encode(digest) else { return }
        try? data.write(to: digestURL, options: .atomic)   // best-effort; history is the source of truth
    }

    /// Returns the saved log, or an empty one if there is no file yet.
    /// A file that will not decode is moved aside, never overwritten.
    func load() -> ClipHistory {
        read().history
    }

    /// `canOverwrite` is false when a file exists but could not be read just now
    /// (locked device, I/O error). Saving then would replace the real log with
    /// an empty one, so callers must not write.
    private func read() -> (history: ClipHistory, canOverwrite: Bool) {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return (ClipHistory(), true)
        }
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            lastSaveError = error
            return (ClipHistory(), false)
        }
        do {
            return (try JSONDecoder().decode(ClipHistory.self, from: data), true)
        } catch {
            // Only start a fresh log once the undecodable file is safely out of the way.
            return (ClipHistory(), quarantineUnreadableFile())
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
            writeDigest(history.digest(limit: ClipStore.digestLimit))
        } catch {
            lastSaveError = error
            throw error
        }
    }

    /// Applies `body` to the latest saved log and writes it back if it changed.
    /// Returns the resulting log; check `lastSaveError` to learn whether it reached disk.
    /// If the existing file cannot be read right now, nothing is changed or written.
    @discardableResult
    func mutate(_ body: (inout ClipHistory) -> Void) -> ClipHistory {
        lastSaveError = nil
        let current = read()
        guard current.canOverwrite else { return current.history }
        var history = current.history
        let before = history
        body(&history)
        if history != before {
            try? save(history)
        }
        return history
    }

    private func quarantineUnreadableFile() -> Bool {
        let stamp = Int(Date().timeIntervalSince1970)
        let target = fileURL.deletingLastPathComponent()
            .appendingPathComponent("history.unreadable-\(stamp).json")
        do {
            try FileManager.default.moveItem(at: fileURL, to: target)
            return true
        } catch {
            lastSaveError = error
            return false
        }
    }
}
