import Foundation

/// Checks that run on the phone itself, so the core logic can be verified on the
/// real device (iOS version, App Group, memory limits) and not only in CI.
enum SelfTest {
    struct Result: Identifiable {
        let name: String
        let passed: Bool
        let detail: String
        var id: String { name }
    }

    /// Runs every check against a throwaway directory, never the user's real log.
    static func runAll() -> [Result] {
        [
            digestTruncatesLongEntries(),
            pinnedItemsSortFirst(),
            storeRoundTripsThroughDigest(),
            fullTextReturnsUntruncatedValue()
        ]
    }

    private static func digestTruncatesLongEntries() -> Result {
        let long = String(repeating: "x", count: ClipHistory.digestTextCap + 500)
        let history = ClipHistory(items: [ClipItem(text: long)])
        let entry = history.digest(limit: 10).items.first
        let ok = entry?.truncated == true && entry?.text.count == ClipHistory.digestTextCap
        return Result(name: "Digest truncates long entries", passed: ok,
                      detail: "truncated=\(entry?.truncated == true), length=\(entry?.text.count ?? -1)")
    }

    private static func pinnedItemsSortFirst() -> Result {
        let older = ClipItem(text: "older", createdAt: Date(timeIntervalSinceNow: -100))
        let newer = ClipItem(text: "newer", createdAt: Date())
        var history = ClipHistory(items: [newer, older])
        history.togglePin(id: older.id)
        let first = history.ordered.first
        let ok = first?.id == older.id && first?.pinned == true
        return Result(name: "Pinned items sort first", passed: ok,
                      detail: "first=\(first?.text ?? "none")")
    }

    private static func storeRoundTripsThroughDigest() -> Result {
        let directory = scratchDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ClipStore(directory: directory)
        _ = store.mutate { $0.add("hello from self-test") }
        let text = store.loadDigest().items.first?.text
        let ok = text == "hello from self-test"
        return Result(name: "Save and reload through digest", passed: ok,
                      detail: ok ? "matched" : "got \(text ?? "nothing")")
    }

    private static func fullTextReturnsUntruncatedValue() -> Result {
        let directory = scratchDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ClipStore(directory: directory)
        let long = String(repeating: "y", count: ClipHistory.digestTextCap + 300)
        _ = store.mutate { $0.add(long) }
        guard let id = store.loadDigest().items.first?.id else {
            return Result(name: "Tap fetches full text", passed: false, detail: "no digest entry")
        }
        let length = store.fullText(for: id)?.count ?? -1
        let ok = length == long.count
        return Result(name: "Tap fetches full text", passed: ok, detail: "length=\(length)")
    }

    private static func scratchDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("clipshelf-selftest-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Resident memory iOS counts against this process, in MB. This is the figure
    /// jetsam compares with the extension limit, so it is the number that matters.
    static func footprintMB() -> Double? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPointer in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), intPointer, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        return Double(info.phys_footprint) / 1_048_576
    }
}
