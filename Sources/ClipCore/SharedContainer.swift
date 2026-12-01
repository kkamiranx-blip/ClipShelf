#if os(iOS)
import Foundation

/// Finds the folder the app and the keyboard both store the log in.
///
/// Sideloading tools re-sign the app under your own Apple ID and usually rename
/// the App Group while doing so, so the identifier cannot be hard-coded. This
/// tries every identifier the installer may have left behind and falls back to
/// a private folder, in which case each side keeps its own log.
enum SharedContainer {
    static let defaultGroup = "group.com.clipshelf.app"
    /// Key AltStore-family installers write into Info.plist with the renamed groups.
    private static let installerGroupsKey = "ALTAppGroups"

    struct Location {
        let directory: URL
        /// True when the app and keyboard really share this folder.
        let isShared: Bool
        let groupID: String?
    }

    static func resolve() -> Location {
        let fileManager = FileManager.default
        for group in candidateGroups() {
            guard let base = fileManager.containerURL(forSecurityApplicationGroupIdentifier: group) else { continue }
            let directory = base.appendingPathComponent("ClipShelf", isDirectory: true)
            if isWritable(directory) {
                return Location(directory: directory, isShared: true, groupID: group)
            }
        }
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let directory = base.appendingPathComponent("ClipShelf", isDirectory: true)
        _ = isWritable(directory)
        return Location(directory: directory, isShared: false, groupID: nil)
    }

    static func candidateGroups() -> [String] {
        var groups: [String] = []
        func collect(from bundle: Bundle?) {
            if let listed = bundle?.object(forInfoDictionaryKey: installerGroupsKey) as? [String] {
                groups.append(contentsOf: listed)
            }
        }
        collect(from: Bundle.main)
        // Inside the keyboard, the containing app is two folders up:
        // ClipShelf.app/PlugIns/ClipShelfKeyboard.appex
        let bundleURL = Bundle.main.bundleURL
        if bundleURL.pathExtension == "appex" {
            let appURL = bundleURL.deletingLastPathComponent().deletingLastPathComponent()
            collect(from: Bundle(url: appURL))
        }
        groups.append(defaultGroup)

        var seen = Set<String>()
        return groups.filter { seen.insert($0).inserted }
    }

    private static func isWritable(_ directory: URL) -> Bool {
        let fileManager = FileManager.default
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            let probe = directory.appendingPathComponent(".probe-\(UUID().uuidString)")
            try Data().write(to: probe)
            try? fileManager.removeItem(at: probe)
            return true
        } catch {
            return false
        }
    }
}
#endif
