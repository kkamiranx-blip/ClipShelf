import Foundation

/// Facts about how this copy of the app was installed, shown in Settings so an
/// install problem (for example a missing keyboard) can be pinned down from a screenshot.
enum Diagnostics {
    struct Row: Identifiable {
        let label: String
        let value: String
        var id: String { label }
    }

    static func collect(location: SharedContainer.Location) -> [Row] {
        let fileManager = FileManager.default
        let bundle = Bundle.main
        let bundlePath = bundle.bundlePath

        var rows: [Row] = []
        rows.append(Row(label: "App bundle ID", value: bundle.bundleIdentifier ?? "unknown"))
        rows.append(Row(
            label: "Installed as a real app",
            value: bundlePath.contains("/Bundle/Application/") ? "Yes" : "No (running inside another app)"
        ))
        rows.append(Row(
            label: "App signed with a profile",
            value: fileManager.fileExists(atPath: bundlePath + "/embedded.mobileprovision") ? "Yes" : "No"
        ))

        let plugInsPath = bundle.builtInPlugInsURL?.path ?? (bundlePath + "/PlugIns")
        let plugIns = ((try? fileManager.contentsOfDirectory(atPath: plugInsPath)) ?? [])
            .filter { $0.hasSuffix(".appex") }

        var extensionID: String?
        if let appex = plugIns.first {
            let appexPath = plugInsPath + "/" + appex
            let info = NSDictionary(contentsOfFile: appexPath + "/Info.plist")
            extensionID = info?["CFBundleIdentifier"] as? String
            rows.append(Row(label: "Keyboard inside the app", value: "Yes (\(appex))"))
            rows.append(Row(label: "Keyboard bundle ID", value: extensionID ?? "unreadable"))
            rows.append(Row(
                label: "Keyboard signed with a profile",
                value: fileManager.fileExists(atPath: appexPath + "/embedded.mobileprovision") ? "Yes" : "No"
            ))
        } else {
            rows.append(Row(
                label: "Keyboard inside the app",
                value: "No. The installer removed it, so iOS has no keyboard to list."
            ))
        }

        let enabledKeyboards = UserDefaults.standard.object(forKey: "AppleKeyboards") as? [String] ?? []
        if let extensionID = extensionID {
            rows.append(Row(
                label: "Keyboard added in iOS Settings",
                value: enabledKeyboards.contains(extensionID) ? "Yes" : "No"
            ))
        }

        rows.append(Row(label: "Extensions inside the app", value: plugIns.isEmpty ? "none" : plugIns.joined(separator: ", ")))
        rows.append(Row(label: "Shared storage group", value: location.groupID ?? "none"))
        rows.append(Row(label: "Groups tried", value: SharedContainer.candidateGroups().joined(separator: ", ")))
        let listed = bundle.object(forInfoDictionaryKey: "ALTAppGroups") as? [String]
        rows.append(Row(label: "Groups listed by installer", value: listed?.joined(separator: ", ") ?? "none"))
        rows.append(Row(label: "iOS", value: ProcessInfo.processInfo.operatingSystemVersionString))
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        rows.append(Row(label: "ClipShelf version", value: "\(version) (\(build))"))
        return rows
    }

    static func text(_ rows: [Row]) -> String {
        rows.map { "\($0.label): \($0.value)" }.joined(separator: "\n")
    }
}
