// Custom KB. Author: Kamal Ahmed.
import XCTest
@testable import ClipCore

final class ClipHistoryTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    func testAddPutsNewestFirst() {
        var history = ClipHistory()
        XCTAssertTrue(history.add("one", now: t0))
        XCTAssertTrue(history.add("two", now: t0.addingTimeInterval(1)))
        XCTAssertEqual(history.items.map(\.text), ["two", "one"])
    }

    func testBlankTextIsIgnored() {
        var history = ClipHistory()
        XCTAssertFalse(history.add(""))
        XCTAssertFalse(history.add("  \n\t "))
        XCTAssertTrue(history.items.isEmpty)
    }

    func testTextIsStoredExactlyIncludingWhitespace() {
        var history = ClipHistory()
        history.add("  padded\n")
        XCTAssertEqual(history.items.first?.text, "  padded\n")
    }

    func testOversizedTextIsSkipped() {
        var history = ClipHistory()
        XCTAssertTrue(history.add(String(repeating: "a", count: ClipHistory.maxTextLength)))
        XCTAssertFalse(history.add(String(repeating: "b", count: ClipHistory.maxTextLength + 1)))
        XCTAssertEqual(history.items.count, 1)
    }

    func testRecopyMovesToTopWithoutDuplicating() {
        var history = ClipHistory()
        history.add("a", now: t0)
        history.add("b", now: t0.addingTimeInterval(1))
        let originalID = history.items[1].id
        history.add("a", now: t0.addingTimeInterval(2))
        XCTAssertEqual(history.items.map(\.text), ["a", "b"])
        XCTAssertEqual(history.items[0].id, originalID)
        XCTAssertEqual(history.items[0].createdAt, t0.addingTimeInterval(2))
    }

    func testRecopyKeepsPin() {
        var history = ClipHistory()
        history.add("a")
        history.togglePin(id: history.items[0].id)
        history.add("b")
        history.add("a")
        XCTAssertEqual(history.items.first(where: { $0.text == "a" })?.pinned, true)
    }

    func testTrimDropsOldestUnpinnedOnly() {
        var history = ClipHistory(maxItems: 10)
        history.add("keep")
        history.togglePin(id: history.items[0].id)
        for index in 0..<15 { history.add("item \(index)") }
        XCTAssertEqual(history.recentItems.count, 10)
        XCTAssertEqual(history.pinnedItems.map(\.text), ["keep"])
        XCTAssertEqual(history.recentItems.first?.text, "item 14")
        XCTAssertEqual(history.recentItems.last?.text, "item 5")
    }

    func testSetMaxItemsClampsAndTrims() {
        var history = ClipHistory()
        for index in 0..<30 { history.add("item \(index)") }
        history.setMaxItems(1)
        XCTAssertEqual(history.maxItems, ClipHistory.maxItemsRange.lowerBound)
        XCTAssertEqual(history.items.count, ClipHistory.maxItemsRange.lowerBound)
        history.setMaxItems(1_000_000)
        XCTAssertEqual(history.maxItems, ClipHistory.maxItemsRange.upperBound)
    }

    func testUnpinningOverLimitTrims() {
        var history = ClipHistory(maxItems: 10)
        history.add("old")
        let oldID = history.items[0].id
        history.togglePin(id: oldID)
        for index in 0..<10 { history.add("item \(index)") }
        history.togglePin(id: oldID)
        XCTAssertEqual(history.items.count, 10)
        XCTAssertFalse(history.items.contains { $0.text == "old" })
    }

    func testOrderedPutsPinnedFirst() {
        var history = ClipHistory()
        history.add("a"); history.add("b"); history.add("c")
        history.togglePin(id: history.items[2].id)
        XCTAssertEqual(history.ordered.map(\.text), ["a", "c", "b"])
    }

    func testCaptureSkipsSameChangeCount() {
        var history = ClipHistory()
        XCTAssertTrue(history.capture(text: "x", changeCount: 5))
        XCTAssertFalse(history.needsCapture(changeCount: 5))
        XCTAssertFalse(history.capture(text: "y", changeCount: 5))
        XCTAssertEqual(history.items.map(\.text), ["x"])
        XCTAssertTrue(history.capture(text: "y", changeCount: 6))
        XCTAssertEqual(history.items.map(\.text), ["y", "x"])
    }

    func testCaptureWithNoTextStillMarksSeen() {
        var history = ClipHistory()
        XCTAssertFalse(history.capture(text: nil, changeCount: 9))
        XCTAssertEqual(history.lastSeenChangeCount, 9)
        XCTAssertTrue(history.items.isEmpty)
    }

    func testDeletedItemIsNotRecapturedForSameChangeCount() {
        var history = ClipHistory()
        history.capture(text: "secret", changeCount: 3)
        history.remove(id: history.items[0].id)
        XCTAssertFalse(history.capture(text: "secret", changeCount: 3))
        XCTAssertTrue(history.items.isEmpty)
    }

    func testRemoveAndClearUnpinned() {
        var history = ClipHistory()
        history.add("a"); history.add("b"); history.add("c")
        history.togglePin(id: history.items[0].id)
        history.remove(id: history.items[1].id)
        XCTAssertEqual(history.items.map(\.text), ["c", "a"])
        history.clearUnpinned()
        XCTAssertEqual(history.items.map(\.text), ["c"])
    }

    func testEmojiParseKeepsOnlyEmojiOnce() {
        XCTAssertEqual(EmojiPins.parse("a1 😂😂 ❤️, 👍🏽 ok ☕️"), ["😂", "❤️", "👍🏽", "☕️"])
        XCTAssertEqual(EmojiPins.parse("hello 123 #"), [])
    }

    func testEmojiPinsSaveAndLoad() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        XCTAssertEqual(EmojiPins.load(from: directory), [])
        EmojiPins.save(["🔥", "✅"], to: directory)
        XCTAssertEqual(EmojiPins.load(from: directory), ["🔥", "✅"])
    }

    func testKeyboardStyleDefaultsClampAndRoundTrip() throws {
        var style = KeyboardStyle()
        XCTAssertEqual(style[.keyHeight], 44)
        XCTAssertNil(style[.key])
        style[.keyHeight] = 500          // out of range: held at the top of the range
        style[.letterSize] = 27.2        // rounded to the slider step
        XCTAssertEqual(style.bottomKeys, "@?.")
        XCTAssertEqual(style.lighting, .off)
        XCTAssertEqual(style.split, .off)
        style.lighting = .wave
        style.split = .landscape
        XCTAssertEqual(style.lighting, .wave)
        XCTAssertTrue(style.lighting.isMoving)
        XCTAssertEqual(style.split, .landscape)
        style.bottomKeys = " , . ! ? ; : "     // spaces dropped, held to four keys
        XCTAssertEqual(style.bottomKeys, ",.!?")
        style[.key] = "FF8800"
        XCTAssertEqual(style[.keyHeight], 64)
        XCTAssertEqual(style[.letterSize], 27)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        XCTAssertEqual(KeyboardStyle.load(from: directory), KeyboardStyle())
        style.save(to: directory)
        XCTAssertEqual(KeyboardStyle.load(from: directory), style)
        XCTAssertEqual(KeyboardStyle.load(from: directory)[.key], "FF8800")
    }

    func testPresetsAreManyUniqueAndKeepLetterSizes() {
        XCTAssertGreaterThanOrEqual(KeyboardPreset.all.count, 100)
        XCTAssertEqual(Set(KeyboardPreset.all.map(\.name)).count, KeyboardPreset.all.count)
        XCTAssertTrue(KeyboardPreset.all.allSatisfy { KeyboardPreset.categories.contains($0.category) })
        var style = KeyboardStyle()
        style[.letterSize] = 31
        let dracula = KeyboardPreset.all.first { $0.name == "Dracula" }
        dracula?.apply(to: &style)
        XCTAssertEqual(style[.key], "44475A")
        XCTAssertEqual(style[.backgroundStrength], 1)
        XCTAssertEqual(style[.letterSize], 31)   // a colour preset leaves the user's sizes alone
    }

    func testClearKeepsSnippets() {
        var history = ClipHistory()
        history.add("a"); history.add("b"); history.add("c")
        history.toggleSnippet(id: history.items[1].id)   // "b"
        history.clearUnpinned()
        XCTAssertEqual(history.items.map(\.text), ["b"])
    }

    func testTrimKeepsSnippets() {
        var history = ClipHistory(maxItems: 10)
        history.add("old")
        history.toggleSnippet(id: history.items[0].id)
        for i in 0..<15 { history.add("clip \(i)") }
        XCTAssertTrue(history.items.contains { $0.text == "old" && $0.isSnippet })
        XCTAssertEqual(history.items.filter { !$0.isSnippet }.count, 10)
    }

    func testUpdate() {
        var history = ClipHistory()
        history.add("a"); history.add("b")
        let bID = history.items[0].id
        XCTAssertFalse(history.update(id: bID, text: "   "))
        XCTAssertFalse(history.update(id: UUID(), text: "zzz"))
        XCTAssertTrue(history.update(id: bID, text: "b2"))
        XCTAssertEqual(history.items.map(\.text), ["b2", "a"])
        XCTAssertTrue(history.update(id: bID, text: "a"))
        XCTAssertEqual(history.items.map(\.text), ["a"])
        XCTAssertEqual(history.items[0].id, bID)
    }

    func testLooksLikeURL() {
        XCTAssertTrue(ClipItem(text: "https://example.com/x").looksLikeURL)
        XCTAssertTrue(ClipItem(text: "  http://a.b  ").looksLikeURL)
        XCTAssertFalse(ClipItem(text: "see https://example.com now").looksLikeURL)
        XCTAssertFalse(ClipItem(text: "just text").looksLikeURL)
        XCTAssertFalse(ClipItem(text: "ftp://a.b").looksLikeURL)
    }

    func testSearch() {
        var history = ClipHistory()
        history.add("Hello World"); history.add("café menu"); history.add("other")
        XCTAssertEqual(history.search("hello").map(\.text), ["Hello World"])
        XCTAssertEqual(history.search("CAFE").map(\.text), ["café menu"])
        XCTAssertEqual(history.search("  ").count, 3)
        XCTAssertTrue(history.search("missing").isEmpty)
    }

    func testDecodingOldOrPartialFileUsesDefaults() throws {
        let history = try JSONDecoder().decode(ClipHistory.self, from: Data("{}".utf8))
        XCTAssertEqual(history, ClipHistory())
        let clamped = try JSONDecoder().decode(ClipHistory.self, from: Data(#"{"maxItems": 999999}"#.utf8))
        XCTAssertEqual(clamped.maxItems, ClipHistory.maxItemsRange.upperBound)
    }
}

final class ClipStoreTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("clipshelf-tests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testDigestCapsAndKeepsChangeCount() {
        var history = ClipHistory()
        history.capture(text: "first", changeCount: 7)
        for i in 0..<300 { history.add("item \(i)") }
        history.togglePin(id: history.items.last!.id)   // pin an old one
        let digest = history.digest(limit: 150)
        XCTAssertEqual(digest.items.count, 150)
        XCTAssertEqual(digest.lastSeenChangeCount, 7)
        XCTAssertEqual(digest.items.first?.pinned, true)          // pinned sorts first
        XCTAssertEqual(digest.items.dropFirst().first?.text, "item 299")
    }

    func testDigestTruncatesLongEntriesAndFlagsThem() {
        var history = ClipHistory()
        let long = String(repeating: "a", count: 5000)
        history.add(long)
        history.add("short one")
        let d = history.digest(limit: 80, textCap: 2000)
        let shortEntry = d.items.first { !$0.truncated }!
        let longEntry = d.items.first { $0.truncated }!
        XCTAssertEqual(shortEntry.text, "short one")
        XCTAssertFalse(shortEntry.truncated)
        XCTAssertEqual(longEntry.text.count, 2000)
        XCTAssertTrue(longEntry.truncated)
    }

    func testDigestEntryCarriesURLAndPinFlags() {
        var history = ClipHistory()
        history.add("https://example.com")
        history.togglePin(id: history.items[0].id)
        let entry = history.digest(limit: 80).items.first!
        XCTAssertTrue(entry.isURL)
        XCTAssertTrue(entry.pinned)
        XCTAssertFalse(entry.truncated)
    }

    func testFullTextFetchesUntruncatedValue() throws {
        let store = ClipStore(directory: directory)
        let long = String(repeating: "z", count: 5000)
        let result = store.mutate { $0.add(long) }
        let id = result.items[0].id
        XCTAssertEqual(store.fullText(for: id)?.count, 5000)
        XCTAssertNil(store.fullText(for: UUID()))
    }

    func testSaveWritesDigestAndLoadDigestReadsIt() throws {
        let store = ClipStore(directory: directory)
        var history = ClipHistory()
        history.capture(text: "hello", changeCount: 4)
        try store.save(history)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.digestURL.path))
        let digest = store.loadDigest()
        XCTAssertEqual(digest.lastSeenChangeCount, 4)
        XCTAssertEqual(digest.items.map(\.text), ["hello"])
    }

    func testLoadDigestFallsBackToHistoryThenPersists() throws {
        let store = ClipStore(directory: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // A history file with no digest beside it (as after upgrading).
        var history = ClipHistory()
        history.capture(text: "legacy", changeCount: 9)
        try Data(JSONEncoder().encode(history)).write(to: store.fileURL)
        try? FileManager.default.removeItem(at: store.digestURL)

        let digest = store.loadDigest()
        XCTAssertEqual(digest.items.map(\.text), ["legacy"])
        XCTAssertEqual(digest.lastSeenChangeCount, 9)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.digestURL.path))
    }

    func testLoadWithNoFileIsEmpty() {
        XCTAssertEqual(ClipStore(directory: directory).load(), ClipHistory())
    }

    func testRoundTripCreatesDirectory() throws {
        let store = ClipStore(directory: directory.appendingPathComponent("nested"))
        var history = ClipHistory(maxItems: 50)
        history.capture(text: "line one\nline two 🙂", changeCount: 12)
        history.togglePin(id: history.items[0].id)
        try store.save(history)
        XCTAssertEqual(store.load(), history)
        XCTAssertNil(store.lastSaveError)
    }

    func testTwoStoresOnOneFileSeeEachOther() {
        let app = ClipStore(directory: directory)
        let keyboard = ClipStore(directory: directory)
        app.mutate { $0.add("from app") }
        let seen = keyboard.mutate { $0.add("from keyboard") }
        XCTAssertEqual(seen.items.map(\.text), ["from keyboard", "from app"])
        XCTAssertEqual(app.load().items.map(\.text), ["from keyboard", "from app"])
    }

    func testMutateWithoutChangeDoesNotWrite() {
        let store = ClipStore(directory: directory)
        store.mutate { _ in }
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL.path))
    }

    func testUnreadableFileIsMovedAsideNotOverwritten() throws {
        let store = ClipStore(directory: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: store.fileURL)
        XCTAssertEqual(store.load(), ClipHistory())
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        XCTAssertEqual(names.filter { $0.hasPrefix("history.unreadable-") }.count, 1)
        XCTAssertFalse(names.contains(ClipStore.fileName))
        let kept = directory.appendingPathComponent(names.first { $0.hasPrefix("history.unreadable-") }!)
        XCTAssertEqual(try Data(contentsOf: kept), Data("not json".utf8))
    }

    func testReadFailureNeverOverwritesExistingLog() throws {
        // A directory where the file should be: it exists but cannot be read as data.
        let store = ClipStore(directory: directory)
        try FileManager.default.createDirectory(at: store.fileURL, withIntermediateDirectories: true)
        let marker = store.fileURL.appendingPathComponent("marker")
        try Data("keep".utf8).write(to: marker)

        let result = store.mutate { $0.add("new clip") }

        XCTAssertTrue(result.items.isEmpty)
        XCTAssertNotNil(store.lastSaveError)
        XCTAssertEqual(try Data(contentsOf: marker), Data("keep".utf8))
    }

    func testErrorFromEarlierFailureIsClearedByNextMutate() throws {
        let store = ClipStore(directory: directory)
        try FileManager.default.createDirectory(at: store.fileURL, withIntermediateDirectories: true)
        store.mutate { $0.add("blocked") }
        XCTAssertNotNil(store.lastSaveError)

        try FileManager.default.removeItem(at: store.fileURL)
        store.mutate { _ in }
        XCTAssertNil(store.lastSaveError)
    }

    func testSaveFailureIsReported() {
        // A regular file where the parent directory should be makes the save fail.
        let blocker = directory!
        try? Data("x".utf8).write(to: blocker)
        let store = ClipStore(directory: blocker.appendingPathComponent("sub"))
        XCTAssertThrowsError(try store.save(ClipHistory(items: [ClipItem(text: "a")])))
        XCTAssertNotNil(store.lastSaveError)
    }
}
