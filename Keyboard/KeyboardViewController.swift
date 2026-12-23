// Custom KB. Author: Kamal Ahmed.
import UIKit

/// The Custom KB keyboard: a full typing keyboard in the iOS 26 style, with a
/// toolbar above the keys (menu, word suggestions, Paste, clipboard) and a
/// clipboard panel that takes the place of the keys.
///
/// Tapping a clip types it at the cursor through the text document proxy, which
/// is ordinary keyboard input, so inserting never raises a paste prompt.
final class KeyboardViewController: UIInputViewController {

    // MARK: Sizes (points), measured against the iOS 26 keyboard

    private static let topPadding: CGFloat = 4
    private static let bottomPadding: CGFloat = 2
    private static let toolbarHeight: CGFloat = 50
    private static let compactToolbarHeight: CGFloat = 40
    private static let compactRowPitch: CGFloat = 39

    /// Characters of each clip shown in the panel. The rest is never processed here.
    private static let previewLength = 240
    /// The keyboard renders only the most recent clips, to stay inside its small
    /// memory budget; the app still shows the full history.
    private static let displayLimit = 60
    /// Clips copied within this many seconds are listed under Just Now.
    private static let justNowWindow: TimeInterval = 15 * 60

    // MARK: Storage

    private let location = SharedContainer.resolve()
    private lazy var store = ClipStore(directory: location.directory)
    /// All disk reads and writes run here, never on the main thread.
    private let ioQueue = DispatchQueue(label: "app.clipshelf.keyboard.io", qos: .userInitiated)

    /// One titled group of rows. `indices` point into `Snapshot.entries`.
    private struct ClipSection {
        let title: String
        var indices: [Int]
    }

    /// What one row shows. Built on the background queue, so scrolling only assigns it.
    private struct RowView {
        let text: String
        let pinned: Bool
        let snippet: Bool
    }

    /// Everything the clip list needs, built off the main thread.
    private struct Snapshot {
        var entries: [ClipDigestEntry] = []
        var views: [RowView] = []
        var sections: [ClipSection] = []
        var favoriteSections: [ClipSection] = []
        var snippetSections: [ClipSection] = []
    }

    private var snapshot = Snapshot()
    private var pendingReload = false
    private var pollTimer: Timer?
    private var lastPolledChangeCount: Int?

    // MARK: Settings (kept by the keyboard itself)

    private let defaults = UserDefaults.standard
    private var numberRowOn: Bool {
        get { defaults.object(forKey: "numberRow") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "numberRow") }
    }
    private var autocorrectOn: Bool {
        get { defaults.object(forKey: "autocorrect") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "autocorrect") }
    }
    private var clicksOn: Bool {
        get { defaults.object(forKey: "keyClicks") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "keyClicks") }
    }
    private var hapticsOn: Bool {
        get { defaults.object(forKey: "haptics") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "haptics") }
    }
    /// Off means nothing copied is read or kept.
    private var loggingOn: Bool {
        get { defaults.object(forKey: "clipLogging") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "clipLogging") }
    }
    private var arabicOn: Bool {
        get { defaults.bool(forKey: "arabic") }
        set { defaults.set(newValue, forKey: "arabic") }
    }
    /// The user's sizes and colours, shared with the app.
    private var style = KeyboardStyle()
    private var languageKeyOn: Bool {
        get { defaults.object(forKey: "languageKey") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "languageKey") }
    }
    private var hintsOn: Bool {
        get { defaults.object(forKey: "keyHints") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "keyHints") }
    }
    /// Off by default: once there are fixed emoji, the bar shows only those.
    private var recentEmojiOn: Bool {
        get { defaults.bool(forKey: "showRecentEmoji") }
        set { defaults.set(newValue, forKey: "showRecentEmoji") }
    }
    private var emojiBarOn: Bool {
        get { defaults.bool(forKey: "emojiBar") }
        set { defaults.set(newValue, forKey: "emojiBar") }
    }
    private var recentEmoji: [String] {
        get { defaults.stringArray(forKey: "recentEmoji") ?? [] }
        set { defaults.set(newValue, forKey: "recentEmoji") }
    }
    private static let starterEmoji = [
        "😂", "❤️", "👍", "🙏", "😭", "🔥", "😊", "😍", "🤣", "😅", "👏", "💯", "🎉", "😎", "🤔", "😉",
        "😘", "🥰", "😁", "😢", "😡", "🙌", "👌", "✅", "💪", "🤝", "👀", "✨", "🥲", "😴", "🤦", "🤷",
        "💔", "😬", "🙄", "😇", "🤩", "😱", "👋", "☕️",
    ]

    // MARK: Views

    private let typingPage = UIView()
    private let clipsPage = UIView()

    private let menuButton = UIButton(type: .system)
    private let suggestionButtons = (0..<3).map { _ in UIButton(type: .system) }
    private let suggestionDividers = (0..<2).map { _ in UIView() }
    private let pasteButton = UIButton(type: .system)
    private let emojiButton = UIButton(type: .system)
    private let suggestionRow = UIStackView()
    private let emojiScroll = UIScrollView()
    private let emojiStack = UIStackView()
    /// Darkens the system backdrop. It fades out at the top and bottom so no edge shows.
    private let shade = CAGradientLayer()
    private let backdrop = LightingBackdrop()
    private let clipsButton = UIButton(type: .system)
    private let typingView = TypingView()

    private let backButton = UIButton(type: .system)
    private let trashButton = UIButton(type: .system)
    private let tabControl = UISegmentedControl(items: ["All", "Favorites", "Snippets"])
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let accessNote = UILabel()
    private static let accessText = "Logging is off. Turn on Allow Full Access for Custom KB in Settings."

    private var heightConstraint: NSLayoutConstraint?
    private var toolbarHeightConstraints: [NSLayoutConstraint] = []
    private var pageTopConstraints: [NSLayoutConstraint] = []
    private var pageBottomConstraints: [NSLayoutConstraint] = []

    // The adjust bar: one slider or colour strip in place of the top bar, so the
    // keys stay on screen and change live while it is dragged.
    private enum AdjustTarget {
        case metric(KeyboardStyle.Metric)
        case paint(KeyboardStyle.Paint)
    }
    private var adjustTarget = AdjustTarget.metric(.keyHeight)
    private let toolbarView = UIView()
    private let adjustBar = UIView()
    private let adjustDone = UIButton(type: .system)
    private let adjustPick = UIButton(type: .system)
    private let adjustSlider = UISlider()
    private let adjustValue = UILabel()
    private let swatchScroll = UIScrollView()
    private let swatchStack = UIStackView()
    private static let swatches = [
        "FFFFFF", "D1D1D6", "8E8E93", "48484A", "2C2C2E", "1C1C1E", "000000", "FF453A", "FF9F0A", "FFD60A",
        "30D158", "63E6E2", "40C8E0", "0A84FF", "5E5CE6", "BF5AF2", "FF375F", "AC8E68",
    ]
    private var showingClips = false
    private var showingEmojiPicker = false
    /// Built the first time it is opened.
    private var emojiPicker: EmojiPickerView?
    private var showingGallery = false
    private var clipsBuilt = false
    private var adjustBuilt = false
    private var showingEmojiKeys = false
    private var emojiKeys: EmojiPickerView?
    private var presetGallery: PresetGalleryView?

    private var activeSections: [ClipSection] {
        switch tabControl.selectedSegmentIndex {
        case 1: return snapshot.favoriteSections
        case 2: return snapshot.snippetSections
        default: return snapshot.sections
        }
    }

    // MARK: Typing state

    /// The word being typed, tracked here so no keystroke has to ask the host app.
    private var currentWord = ""
    /// The last few characters typed here, for double-space and auto-capitals.
    private var typedTail = ""
    private var lastSpaceTime: TimeInterval = 0
    /// When this keyboard last changed the text itself. Text-change callbacks soon
    /// after are our own echo and need no fresh read of the host app.
    private var lastOwnEdit: TimeInterval = 0
    private var autocapType: UITextAutocapitalizationType = .sentences
    private var fieldAllowsCorrection = true
    private var deleteDelayTimer: Timer?
    private var deleteRepeatTimer: Timer?
    private var deleteRepeats = 0
    /// Dictionary lookups run here, so a slow lookup never holds up a key press.
    private let suggestQueue = DispatchQueue(label: "app.clipshelf.keyboard.suggest", qos: .userInitiated)
    private var suggestGeneration = 0
    /// The correction already worked out for the word being typed, so space doesn't wait on the dictionary.
    private var cachedFix: (word: String, fix: String?)?
    /// Used on `suggestQueue` only.
    private lazy var backgroundChecker = UITextChecker()

    private enum Suggestion {
        /// Keep the word exactly as typed.
        case keep(String)
        /// Replace the word being typed.
        case word(String, autocorrect: Bool)
        /// Type a recent clip.
        case clip(Int)
    }
    private var suggestions: [Suggestion] = []

    private lazy var checker = UITextChecker()
    private lazy var checkerLanguage: String = {
        let available = UITextChecker.availableLanguages
        return available.first { $0 == "en_US" } ?? available.first { $0.hasPrefix("en") } ?? "en_US"
    }()
    /// The user's own text replacements from Settings › General › Keyboard, keyed by shortcut.
    private var replacements: [String: String] = [:]
    /// Common words typed without their apostrophe or capital.
    private static let quickFixes: [String: String] = [
        "i": "I", "im": "I'm", "ive": "I've", "ill": "I'll", "id": "I'd",
        "dont": "don't", "cant": "can't", "wont": "won't", "didnt": "didn't", "doesnt": "doesn't",
        "isnt": "isn't", "arent": "aren't", "wasnt": "wasn't", "werent": "weren't", "havent": "haven't",
        "hasnt": "hasn't", "couldnt": "couldn't", "shouldnt": "shouldn't", "wouldnt": "wouldn't",
        "thats": "that's", "whats": "what's", "theyre": "they're", "youre": "you're", "youve": "you've",
        "lets": "let's", "theres": "there's", "heres": "here's",
    ]

    // MARK: Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        // Lets the keyboard set its own height, so the system never leaves a band of
        // an earlier keyboard's height above it.
        inputView?.allowsSelfSizing = true
        style = KeyboardStyle.load(from: location.directory)
        buildInterface()
        _ = store   // force the lazy init on the main thread
        requestSupplementaryLexicon { [weak self] lexicon in
            var map: [String: String] = [:]
            for entry in lexicon.entries where entry.userInput != entry.documentText {
                map[entry.userInput.lowercased()] = entry.documentText
            }
            DispatchQueue.main.async { self?.replacements = map }
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // An empty label takes no height, so the list moves up when the note isn't needed.
        accessNote.text = hasFullAccess ? nil : Self.accessText
        showingClips = false
        showingEmojiPicker = false
        showingGallery = false
        showingEmojiKeys = false
        applyMode(animated: false)
        typingView.resetPage()
        // Pick up sizes and colours changed in the app since the keyboard last showed.
        style = KeyboardStyle.load(from: location.directory)
        applySettings()
        applyEmojiMode(rebuild: true)
        updateShade()
        currentWord = ""
        typedTail = ""
        lastOwnEdit = 0
        readField()
        // Read only the small digest, off the main thread, so the keyboard opens
        // immediately however large the full history has grown.
        ioQueue.async { [weak self] in
            guard let self = self else { return }
            let digest = self.store.loadDigest()
            let snap = self.makeSnapshot(Array(digest.items.prefix(Self.displayLimit)))
            DispatchQueue.main.async {
                self.lastPolledChangeCount = digest.lastSeenChangeCount
                self.showRows(snap)
                self.startPolling()
                self.captureIfNeeded()   // no-op unless a new copy appeared since
            }
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // iOS holds back touches near the screen edges while it checks for its own
        // swipes, which makes the outer keys feel late. Keys don't need that wait.
        view.window?.gestureRecognizers?.forEach {
            $0.delaysTouchesBegan = false
            $0.delaysTouchesEnded = false
        }
        // After a switch from another keyboard the system can keep that keyboard's height
        // and leave an empty band above ours. Re-applying our height makes it resize.
        if let height = heightConstraint {
            height.isActive = false
            height.isActive = true
            view.setNeedsLayout()
            view.superview?.setNeedsLayout()
        }
        // The host app has the field ready by now, so shift and suggestions are right from the first key.
        readField()
        // Load the dictionary before the first word, off the main thread.
        let language = checkerLanguage
        suggestQueue.async { [weak self] in
            guard let self = self else { return }
            _ = self.backgroundChecker.rangeOfMisspelledWord(
                in: "teh", range: NSRange(location: 0, length: 3), startingAt: 0, wrap: false, language: language)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shade.frame = view.bounds
        CATransaction.commit()
    }

    private func updateShade() {
        backdrop.style = style
        let strength = Float(style[.backgroundStrength])
        if let custom = style[.background].flatMap({ UIColor(hex: $0) }) {
            shade.colors = [custom.cgColor, custom.cgColor, custom.withAlphaComponent(0).cgColor]
            shade.opacity = strength
        } else {
            let black = UIColor.black.cgColor
            shade.colors = [black, black, UIColor.clear.cgColor]
            shade.opacity = traitCollection.userInterfaceStyle == .dark ? strength : strength * 0.18
        }
    }

    private func updateHeight() {
        let compact = traitCollection.verticalSizeClass == .compact
        let toolbar = compact ? Self.compactToolbarHeight : Self.toolbarHeight
        let pitch = compact ? Self.compactRowPitch : CGFloat(style[.keyHeight] + style[.rowGap])
        let rows = 4 + (numberRowOn ? TypingView.numberRowWeight : 0)
        let top = CGFloat(style[.topInset]), bottom = CGFloat(style[.bottomInset])
        toolbarHeightConstraints.forEach { $0.constant = toolbar }
        pageTopConstraints.forEach { $0.constant = top }
        pageBottomConstraints.forEach { $0.constant = -bottom }
        let height = top + toolbar + pitch * rows + bottom
        if heightConstraint?.constant != height { heightConstraint?.constant = height }
    }

    private func applySettings() {
        typingView.clicksOn = clicksOn
        typingView.hapticsOn = hapticsOn
        typingView.batch {
            typingView.showsGlobe = needsInputModeSwitchKey
            typingView.showsNumberRow = numberRowOn
            typingView.showsHints = hintsOn
            typingView.showsLanguageKey = languageKeyOn
            typingView.style = style
            typingView.arabic = arabicOn
        }
        updateShade()
        menuButton.menu = makeMenu()
        updateHeight()
    }

    // MARK: Clipboard capture

    private func startPolling() {
        pollTimer?.invalidate()
        // Scheduled on the main run loop, so the block always runs on the main thread.
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.captureIfNeeded()
            }
        }
    }

    /// Logs the clipboard if it changed since anyone last looked. Reading the
    /// clipboard needs Full Access; `changeCount` is checked first so the
    /// contents are only read when there is something new.
    private func captureIfNeeded() {
        guard hasFullAccess, loggingOn else { return }
        let pasteboard = UIPasteboard.general
        let changeCount = pasteboard.changeCount
        guard changeCount != lastPolledChangeCount else { return }
        lastPolledChangeCount = changeCount

        var text: String?
        if pasteboard.hasStrings {
            text = pasteboard.string
        } else if pasteboard.hasURLs {
            text = pasteboard.url?.absoluteString
        }
        // A new copy is the only time the full history is touched.
        ioQueue.async { [weak self] in
            guard let self = self else { return }
            let result = self.store.mutate { $0.capture(text: text, changeCount: changeCount) }
            let snap = self.makeSnapshot(result.digest(limit: Self.displayLimit).items)
            DispatchQueue.main.async { self.showRows(snap) }
        }
    }

    /// Runs a store change off the main thread, then refreshes the visible list.
    private func mutate(_ body: @escaping (inout ClipHistory) -> Void) {
        ioQueue.async { [weak self] in
            guard let self = self else { return }
            let snap = self.makeSnapshot(self.store.mutate(body).digest(limit: Self.displayLimit).items)
            DispatchQueue.main.async { self.showRows(snap) }
        }
    }

    /// Builds the row text and groups. Runs on the background queue only.
    /// Pinned clips sort first upstream, so each group is one contiguous run.
    private func makeSnapshot(_ entries: [ClipDigestEntry]) -> Snapshot {
        let calendar = Calendar.current
        let now = Date()
        var snap = Snapshot(entries: entries)
        for (index, item) in entries.enumerated() {
            // Cut first, so cleanup never scans the whole clip.
            let text = String(item.text.prefix(Self.previewLength))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            snap.views.append(RowView(text: text, pinned: item.pinned, snippet: item.snippet == true))

            let title: String
            if item.pinned {
                title = "Favorites"
            } else if now.timeIntervalSince(item.createdAt) < Self.justNowWindow {
                title = "Just Now"
            } else if calendar.isDateInToday(item.createdAt) {
                title = "Earlier Today"
            } else if calendar.isDateInYesterday(item.createdAt) {
                title = "Yesterday"
            } else {
                title = "Earlier"
            }
            if let last = snap.sections.last, last.title == title {
                snap.sections[snap.sections.count - 1].indices.append(index)
            } else {
                snap.sections.append(ClipSection(title: title, indices: [index]))
            }
        }
        let favoriteRows = entries.indices.filter { entries[$0].pinned }
        if !favoriteRows.isEmpty {
            snap.favoriteSections = [ClipSection(title: "Favorites", indices: favoriteRows)]
        }
        let snippetRows = entries.indices.filter { entries[$0].snippet == true }
        if !snippetRows.isEmpty {
            snap.snippetSections = [ClipSection(title: "Snippets", indices: snippetRows)]
        }
        return snap
    }

    /// Applies a new list, but waits for scrolling to stop so the list never jumps under a finger.
    private func showRows(_ next: Snapshot) {
        guard next.entries != snapshot.entries else { return }
        snapshot = next
        if currentWord.isEmpty { scheduleSuggestions() }   // recent clips feed the empty bar
        if tableView.isDragging || tableView.isDecelerating {
            pendingReload = true
        } else {
            applyRows()
        }
    }

    private func applyRows() {
        pendingReload = false
        guard clipsBuilt else { return }   // the list is built when it is first opened
        tableView.reloadData()
        updateEmptyState()
    }

    private func updateEmptyState() {
        guard activeSections.isEmpty else {
            tableView.backgroundView = nil
            return
        }
        var config = UIContentUnavailableConfiguration.empty()
        switch tabControl.selectedSegmentIndex {
        case 1:
            config.image = UIImage(systemName: "star")
            config.text = "No Favorites"
            config.secondaryText = "Swipe a clip to add it to Favorites."
        case 2:
            config.image = UIImage(systemName: "text.badge.star")
            config.text = "No Snippets"
            config.secondaryText = "Swipe a clip and tap Snippet to keep it for good."
        default:
            config.image = UIImage(systemName: "list.clipboard")
            config.text = "No Clips Yet"
            config.secondaryText = hasFullAccess
                ? "Anything you copy shows up here."
                : "Turn on Allow Full Access for Custom KB in Settings › General › Keyboard › Keyboards."
        }
        tableView.backgroundView = UIContentUnavailableView(configuration: config)
    }

    // MARK: Interface

    /// A Liquid Glass button on iOS 26 and later, a soft grey one before.
    private func glassConfiguration() -> UIButton.Configuration {
        var config: UIButton.Configuration
        if #available(iOS 26.0, *) {
            config = .glass()
        } else {
            config = .gray()
        }
        config.baseForegroundColor = .label
        config.cornerStyle = .capsule
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)
        return config
    }

    private func styleCircle(_ button: UIButton, symbol: String, label: String, symbolSize: CGFloat = 15) {
        var config = glassConfiguration()
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: symbolSize, weight: .medium)
        config.image = UIImage(systemName: symbol)
        config.contentInsets = .zero
        button.configuration = config
        button.accessibilityLabel = label
        button.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: 36),
            button.heightAnchor.constraint(equalToConstant: 36),
        ])
    }

    private func buildInterface() {
        let root = view!
        // Solid right up to the top edge, so no lighter band shows above the top bar.
        shade.locations = [0, 0.9, 1]
        shade.cornerRadius = 27
        shade.cornerCurve = .continuous
        shade.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        shade.masksToBounds = true
        root.layer.insertSublayer(shade, at: 0)
        // Whole-keyboard RGB lighting sits above the shade and below everything else.
        backdrop.frame = root.bounds
        backdrop.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        backdrop.layer.cornerRadius = 27
        backdrop.layer.cornerCurve = .continuous
        backdrop.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        backdrop.layer.masksToBounds = true
        root.addSubview(backdrop)
        updateShade()
        for page in [typingPage, clipsPage] {
            page.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(page)
            let top = page.topAnchor.constraint(equalTo: root.topAnchor, constant: Self.topPadding)
            let bottom = page.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -Self.bottomPadding)
            pageTopConstraints.append(top)
            pageBottomConstraints.append(bottom)
            NSLayoutConstraint.activate([
                top, bottom,
                page.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                page.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            ])
        }
        // Only the typing page is built now. The clipboard list and the adjust bar are
        // built the first time they are opened, so the keyboard appears sooner.
        buildTypingPage()

        let height = root.heightAnchor.constraint(equalToConstant: 300)
        height.priority = UILayoutPriority(999)
        height.isActive = true
        heightConstraint = height
        applySettings()
    }

    private func buildTypingPage() {
        // Menu and emoji on the left, Paste and clipboard on the right. These four are
        // pinned in place; only the strip between them changes.
        styleCircle(menuButton, symbol: "ellipsis", label: "Menu")
        menuButton.showsMenuAsPrimaryAction = true
        styleCircle(emojiButton, symbol: "face.smiling", label: "Emoji bar")
        emojiButton.addTarget(self, action: #selector(toggleEmojiBar), for: .touchUpInside)
        styleCircle(pasteButton, symbol: "doc.on.clipboard", label: "Paste", symbolSize: 12.5)
        pasteButton.addTarget(self, action: #selector(pasteTapped), for: .touchUpInside)
        styleCircle(clipsButton, symbol: "list.clipboard", label: "Clipboard")
        clipsButton.addTarget(self, action: #selector(openClipboard), for: .touchUpInside)

        suggestionRow.axis = .horizontal
        suggestionRow.distribution = .fillEqually
        for (i, button) in suggestionButtons.enumerated() {
            var config = UIButton.Configuration.plain()
            config.baseForegroundColor = .label
            config.cornerStyle = .capsule
            config.titleLineBreakMode = .byTruncatingTail
            config.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4)
            button.configuration = config
            button.tag = i
            button.addTarget(self, action: #selector(suggestionTapped(_:)), for: .touchUpInside)
            suggestionRow.addArrangedSubview(button)
        }
        for (i, divider) in suggestionDividers.enumerated() {
            divider.backgroundColor = .separator
            divider.translatesAutoresizingMaskIntoConstraints = false
            suggestionRow.addSubview(divider)
            NSLayoutConstraint.activate([
                divider.widthAnchor.constraint(equalToConstant: 0.5),
                divider.heightAnchor.constraint(equalToConstant: 15),
                divider.centerYAnchor.constraint(equalTo: suggestionRow.centerYAnchor),
                divider.centerXAnchor.constraint(equalTo: suggestionButtons[i].trailingAnchor),
            ])
        }

        emojiScroll.showsHorizontalScrollIndicator = false
        emojiStack.axis = .horizontal
        emojiStack.spacing = 1
        emojiStack.translatesAutoresizingMaskIntoConstraints = false
        emojiScroll.addSubview(emojiStack)
        NSLayoutConstraint.activate([
            emojiStack.leadingAnchor.constraint(equalTo: emojiScroll.contentLayoutGuide.leadingAnchor),
            emojiStack.trailingAnchor.constraint(equalTo: emojiScroll.contentLayoutGuide.trailingAnchor),
            emojiStack.topAnchor.constraint(equalTo: emojiScroll.contentLayoutGuide.topAnchor),
            emojiStack.bottomAnchor.constraint(equalTo: emojiScroll.contentLayoutGuide.bottomAnchor),
            emojiStack.heightAnchor.constraint(equalTo: emojiScroll.frameLayoutGuide.heightAnchor),
        ])

        let toolbar = toolbarView
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        typingPage.addSubview(toolbar)
        let middle = UIView()
        middle.translatesAutoresizingMaskIntoConstraints = false
        middle.clipsToBounds = true
        for strip in [suggestionRow, emojiScroll] {
            strip.translatesAutoresizingMaskIntoConstraints = false
            middle.addSubview(strip)
            NSLayoutConstraint.activate([
                strip.topAnchor.constraint(equalTo: middle.topAnchor),
                strip.bottomAnchor.constraint(equalTo: middle.bottomAnchor),
                strip.leadingAnchor.constraint(equalTo: middle.leadingAnchor),
                strip.trailingAnchor.constraint(equalTo: middle.trailingAnchor),
            ])
        }
        for item in [menuButton, emojiButton, middle, pasteButton, clipsButton] {
            toolbar.addSubview(item)
        }
        for button in [menuButton, emojiButton, pasteButton, clipsButton] {
            // Centred in the bar with even space above and below, as in the first builds.
            button.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor).isActive = true
        }

        typingView.delegate = self
        typingView.globeButton.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        typingView.translatesAutoresizingMaskIntoConstraints = false
        typingPage.addSubview(typingView)

        let toolbarHeight = toolbar.heightAnchor.constraint(equalToConstant: Self.toolbarHeight)
        toolbarHeightConstraints.append(toolbarHeight)
        NSLayoutConstraint.activate([
            toolbar.topAnchor.constraint(equalTo: typingPage.topAnchor),
            toolbar.leadingAnchor.constraint(equalTo: typingPage.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: typingPage.trailingAnchor),
            toolbarHeight,
            menuButton.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor, constant: 8),
            emojiButton.leadingAnchor.constraint(equalTo: menuButton.trailingAnchor, constant: 6),
            clipsButton.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor, constant: -8),
            pasteButton.trailingAnchor.constraint(equalTo: clipsButton.leadingAnchor, constant: -6),
            middle.leadingAnchor.constraint(equalTo: emojiButton.trailingAnchor, constant: 6),
            middle.trailingAnchor.constraint(equalTo: pasteButton.leadingAnchor, constant: -6),
            middle.topAnchor.constraint(equalTo: toolbar.topAnchor),
            middle.bottomAnchor.constraint(equalTo: toolbar.bottomAnchor),
            typingView.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
            typingView.leadingAnchor.constraint(equalTo: typingPage.leadingAnchor),
            typingView.trailingAnchor.constraint(equalTo: typingPage.trailingAnchor),
            typingView.bottomAnchor.constraint(equalTo: typingPage.bottomAnchor),
        ])
        renderSuggestions()
    }

    // MARK: Adjust bar

    private func buildAdjustBar() {
        styleCircle(adjustDone, symbol: "checkmark", label: "Done adjusting")
        adjustDone.addTarget(self, action: #selector(closeAdjust), for: .touchUpInside)

        var pick = UIButton.Configuration.gray()
        pick.cornerStyle = .capsule
        pick.baseForegroundColor = .label
        pick.image = UIImage(systemName: "chevron.up.chevron.down")
        pick.imagePlacement = .trailing
        pick.imagePadding = 4
        pick.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
        pick.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 10, bottom: 0, trailing: 8)
        pick.titleLineBreakMode = .byTruncatingTail
        adjustPick.configuration = pick
        adjustPick.showsMenuAsPrimaryAction = true
        adjustPick.setContentCompressionResistancePriority(.required, for: .horizontal)
        adjustPick.heightAnchor.constraint(equalToConstant: 34).isActive = true

        adjustSlider.addTarget(self, action: #selector(adjustSliderMoved), for: .valueChanged)
        adjustSlider.addTarget(self, action: #selector(adjustSliderReleased),
                               for: [.touchUpInside, .touchUpOutside, .touchCancel])
        adjustSlider.setContentHuggingPriority(.defaultLow, for: .horizontal)

        adjustValue.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        adjustValue.textAlignment = .right
        adjustValue.widthAnchor.constraint(equalToConstant: 40).isActive = true

        swatchScroll.showsHorizontalScrollIndicator = false
        swatchStack.axis = .horizontal
        swatchStack.spacing = 8
        swatchStack.alignment = .center
        swatchStack.translatesAutoresizingMaskIntoConstraints = false
        swatchScroll.addSubview(swatchStack)
        NSLayoutConstraint.activate([
            swatchStack.leadingAnchor.constraint(equalTo: swatchScroll.contentLayoutGuide.leadingAnchor),
            swatchStack.trailingAnchor.constraint(equalTo: swatchScroll.contentLayoutGuide.trailingAnchor),
            swatchStack.topAnchor.constraint(equalTo: swatchScroll.contentLayoutGuide.topAnchor),
            swatchStack.bottomAnchor.constraint(equalTo: swatchScroll.contentLayoutGuide.bottomAnchor),
            swatchStack.heightAnchor.constraint(equalTo: swatchScroll.frameLayoutGuide.heightAnchor),
            swatchScroll.heightAnchor.constraint(equalToConstant: 36),
        ])

        let row = UIStackView(arrangedSubviews: [adjustDone, adjustPick, adjustSlider, swatchScroll, adjustValue])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false
        adjustBar.addSubview(row)
        adjustBar.isHidden = true
        adjustBar.translatesAutoresizingMaskIntoConstraints = false
        typingPage.addSubview(adjustBar)
        NSLayoutConstraint.activate([
            adjustBar.topAnchor.constraint(equalTo: toolbarView.topAnchor),
            adjustBar.bottomAnchor.constraint(equalTo: toolbarView.bottomAnchor),
            adjustBar.leadingAnchor.constraint(equalTo: toolbarView.leadingAnchor),
            adjustBar.trailingAnchor.constraint(equalTo: toolbarView.trailingAnchor),
            row.leadingAnchor.constraint(equalTo: adjustBar.leadingAnchor, constant: 8),
            row.trailingAnchor.constraint(equalTo: adjustBar.trailingAnchor, constant: -10),
            row.centerYAnchor.constraint(equalTo: adjustBar.centerYAnchor),
            row.heightAnchor.constraint(equalToConstant: 36),
        ])
    }

    private func openAdjust() {
        if !adjustBuilt {
            adjustBuilt = true
            buildAdjustBar()
        }
        showingClips = false
        showingEmojiPicker = false
        applyMode(animated: false)
        toolbarView.isHidden = true
        adjustBar.isHidden = false
        refreshAdjustBar()
    }

    @objc private func closeAdjust() {
        style.save(to: location.directory)
        adjustBar.isHidden = true
        toolbarView.isHidden = false
    }

    /// Shows the slider or the colour strip for the chosen setting.
    private func refreshAdjustBar() {
        var config = adjustPick.configuration
        var attributes = AttributeContainer()
        attributes.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
        switch adjustTarget {
        case .metric(let metric):
            config?.attributedTitle = AttributedString(metric.title, attributes: attributes)
            adjustSlider.minimumValue = Float(metric.range.lowerBound)
            adjustSlider.maximumValue = Float(metric.range.upperBound)
            adjustSlider.value = Float(style[metric])
            adjustSlider.isHidden = false
            adjustValue.isHidden = false
            swatchScroll.isHidden = true
            showAdjustValue()
        case .paint(let paint):
            config?.attributedTitle = AttributedString(paint.title, attributes: attributes)
            adjustSlider.isHidden = true
            adjustValue.isHidden = true
            swatchScroll.isHidden = false
            buildSwatches(for: paint)
        }
        adjustPick.configuration = config
        adjustPick.menu = makeAdjustMenu()
    }

    private func showAdjustValue() {
        guard case .metric(let metric) = adjustTarget else { return }
        let value = style[metric]
        adjustValue.text = metric.isFraction ? "\(Int((value * 100).rounded()))%" : String(format: "%g", value)
    }

    private func makeAdjustMenu() -> UIMenu {
        let sizes = KeyboardStyle.Metric.allCases.map { metric -> UIAction in
            var on = false
            if case .metric(let current) = adjustTarget { on = current == metric }
            return UIAction(title: metric.title, state: on ? .on : .off) { [weak self] _ in
                self?.adjustTarget = .metric(metric)
                self?.refreshAdjustBar()
            }
        }
        let paints = KeyboardStyle.Paint.allCases.map { paint -> UIAction in
            var on = false
            if case .paint(let current) = adjustTarget { on = current == paint }
            return UIAction(title: paint.title, state: on ? .on : .off) { [weak self] _ in
                self?.adjustTarget = .paint(paint)
                self?.refreshAdjustBar()
            }
        }
        let reset = UIAction(title: "Reset Everything", image: UIImage(systemName: "arrow.counterclockwise"),
                             attributes: .destructive) { [weak self] _ in
            guard let self = self else { return }
            self.style = KeyboardStyle()
            self.style.save(to: self.location.directory)
            self.applyStyle()
            self.refreshAdjustBar()
        }
        let gallery = UIAction(title: "Preset Gallery", image: UIImage(systemName: "square.grid.2x2")) { [weak self] _ in
            self?.openPresetGallery()
        }
        let presets = UIMenu(title: "Presets by Name", image: UIImage(systemName: "swatchpalette"),
                             children: KeyboardPreset.categories.map { category in
            UIMenu(title: category, children: KeyboardPreset.all.filter { $0.category == category }.map { preset in
                UIAction(title: preset.name) { [weak self] _ in
                    guard let self = self else { return }
                    preset.apply(to: &self.style)
                    self.style.save(to: self.location.directory)
                    self.applyStyle()
                    self.refreshAdjustBar()
                }
            })
        })
        return UIMenu(children: [
            gallery,
            presets,
            UIMenu(title: "Sizes and Positions", options: .displayInline, children: sizes),
            UIMenu(title: "Colours", options: .displayInline, children: paints),
            UIMenu(options: .displayInline, children: [reset]),
        ])
    }

    /// Redraws everything the style touches. Cheap enough to run on every slider tick.
    private func applyStyle() {
        typingView.style = style
        updateHeight()
        updateShade()
    }

    @objc private func adjustSliderMoved() {
        guard case .metric(let metric) = adjustTarget else { return }
        style[metric] = Double(adjustSlider.value)
        showAdjustValue()
        applyStyle()
    }

    @objc private func adjustSliderReleased() {
        style.save(to: location.directory)
    }

    /// Opens the grid of keyboard pictures, in place of the keys.
    private func openPresetGallery() {
        let gallery: PresetGalleryView
        if let existing = presetGallery {
            gallery = existing
        } else {
            gallery = PresetGalleryView(headerHeight: 42)
            gallery.isHidden = true
            gallery.onPick = { [weak self] preset in
                guard let self = self else { return }
                preset.apply(to: &self.style)
                self.style.save(to: self.location.directory)
                self.applyStyle()
                self.closePresetGallery()
            }
            gallery.onDone = { [weak self] in self?.closePresetGallery() }
            gallery.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(gallery)
            NSLayoutConstraint.activate([
                gallery.topAnchor.constraint(equalTo: view.topAnchor, constant: Self.topPadding),
                gallery.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                gallery.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                gallery.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -Self.bottomPadding),
            ])
            presetGallery = gallery
        }
        gallery.base = style
        showingClips = false
        showingEmojiPicker = false
        showingGallery = true
        applyMode(animated: true)
    }

    private func closePresetGallery() {
        showingGallery = false
        applyMode(animated: true)
        if adjustBuilt && !adjustBar.isHidden { refreshAdjustBar() }
    }

    private func buildSwatches(for paint: KeyboardStyle.Paint) {
        swatchStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let current = style[paint]
        func add(_ hex: String?) {
            let button = UIButton(type: .custom)
            button.layer.cornerRadius = 14
            button.layer.borderWidth = hex == current ? 2.5 : 0.5
            button.layer.borderColor = (hex == current ? UIColor.systemBlue : UIColor.separator).cgColor
            if let hex = hex {
                button.backgroundColor = UIColor(hex: hex)
                button.accessibilityLabel = "Colour \(hex)"
            } else {
                // No colour: back to the standard look.
                button.setImage(UIImage(systemName: "circle.slash"), for: .normal)
                button.tintColor = .label
                button.accessibilityLabel = "Standard colour"
            }
            button.widthAnchor.constraint(equalToConstant: 28).isActive = true
            button.heightAnchor.constraint(equalToConstant: 28).isActive = true
            button.addAction(UIAction { [weak self] _ in
                guard let self = self else { return }
                self.style[paint] = hex
                self.style.save(to: self.location.directory)
                self.applyStyle()
                self.buildSwatches(for: paint)
            }, for: .touchUpInside)
            swatchStack.addArrangedSubview(button)
        }
        add(nil)
        Self.swatches.forEach { add($0) }
    }

    // MARK: Emoji bar

    @objc private func toggleEmojiBar() {
        emojiBarOn.toggle()
        applyEmojiMode(rebuild: true)
    }

    /// Shows either the emoji strip or the word suggestions between the fixed buttons.
    private func applyEmojiMode(rebuild: Bool) {
        let on = emojiBarOn
        if on && (rebuild || emojiStack.arrangedSubviews.isEmpty) { buildEmojiBar() }
        suggestionRow.isHidden = on
        emojiScroll.isHidden = !on
        var config = emojiButton.configuration
        config?.image = UIImage(systemName: on ? "keyboard" : "face.smiling")
        config?.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: on ? 12.5 : 15, weight: .medium)
        emojiButton.configuration = config
        emojiButton.accessibilityLabel = on ? "Word suggestions" : "Emoji bar"
    }

    /// The user's fixed emoji first, in their order, then recently used ones and a starter set.
    private func buildEmojiBar() {
        emojiStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let pinned = EmojiPins.load(from: location.directory)
        var seen = Set<String>()
        func add(_ emoji: String, isPinned: Bool) {
            guard seen.insert(emoji).inserted else { return }
            let button = UIButton(type: .custom)
            button.setTitle(emoji, for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 24)
            button.widthAnchor.constraint(equalToConstant: 38).isActive = true
            button.addTarget(self, action: #selector(emojiTapped(_:)), for: .touchUpInside)
            // Touch and hold for the menu.
            var actions: [UIAction] = []
            if isPinned {
                actions.append(UIAction(title: "Move to Front", image: UIImage(systemName: "arrow.left.to.line")) { [weak self] _ in
                    self?.changePins { $0.removeAll { $0 == emoji }; $0.insert(emoji, at: 0) }
                })
                actions.append(UIAction(title: "Unpin", image: UIImage(systemName: "pin.slash")) { [weak self] _ in
                    self?.changePins { $0.removeAll { $0 == emoji } }
                })
            } else {
                actions.append(UIAction(title: "Pin", image: UIImage(systemName: "pin")) { [weak self] _ in
                    self?.changePins { $0.append(emoji) }
                })
            }
            button.menu = UIMenu(children: actions)
            emojiStack.addArrangedSubview(button)
        }
        pinned.forEach { add($0, isPinned: true) }
        if !pinned.isEmpty && recentEmojiOn {
            let gap = UIView()
            gap.widthAnchor.constraint(equalToConstant: 9).isActive = true
            let line = UIView()
            line.backgroundColor = .separator
            line.translatesAutoresizingMaskIntoConstraints = false
            gap.addSubview(line)
            NSLayoutConstraint.activate([
                line.widthAnchor.constraint(equalToConstant: 0.5),
                line.heightAnchor.constraint(equalToConstant: 18),
                line.centerXAnchor.constraint(equalTo: gap.centerXAnchor),
                line.centerYAnchor.constraint(equalTo: gap.centerYAnchor),
            ])
            emojiStack.addArrangedSubview(gap)
        }
        // With fixed emoji set, the rest only shows when Recent Emoji is switched on.
        // With none set, the starter set shows so there is something to pin.
        if pinned.isEmpty {
            for emoji in (recentEmojiOn ? recentEmoji : []) + Self.starterEmoji { add(emoji, isPinned: false) }
        } else if recentEmojiOn {
            for emoji in recentEmoji + Self.starterEmoji { add(emoji, isPinned: false) }
        }
        // The last item opens the grid for choosing which emoji are fixed.
        var plus = UIButton.Configuration.plain()
        plus.image = UIImage(systemName: "plus.circle")
        plus.baseForegroundColor = .secondaryLabel
        plus.contentInsets = .zero
        let choose = UIButton(configuration: plus)
        choose.accessibilityLabel = "Choose emoji"
        choose.widthAnchor.constraint(equalToConstant: 38).isActive = true
        choose.addTarget(self, action: #selector(openEmojiPicker), for: .touchUpInside)
        emojiStack.addArrangedSubview(choose)
        emojiScroll.contentOffset = .zero
    }

    /// Opens the grid for choosing fixed emoji, in place of the keys.
    @objc private func openEmojiPicker() {
        let picker: EmojiPickerView
        if let existing = emojiPicker {
            picker = existing
            picker.refresh()
        } else {
            picker = EmojiPickerView(directory: location.directory, headerHeight: 42)
            picker.isHidden = true
            picker.onDone = { [weak self] in
                guard let self = self else { return }
                self.showingEmojiPicker = false
                self.emojiBarOn = true
                self.applyEmojiMode(rebuild: true)
                self.applyMode(animated: true)
            }
            picker.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(picker)
            NSLayoutConstraint.activate([
                picker.topAnchor.constraint(equalTo: view.topAnchor, constant: Self.topPadding),
                picker.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                picker.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                picker.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -Self.bottomPadding),
            ])
            emojiPicker = picker
        }
        picker.hapticsOn = hapticsOn
        showingClips = false
        showingEmojiPicker = true
        applyMode(animated: true)
    }

    private func changePins(_ body: (inout [String]) -> Void) {
        var pins = EmojiPins.load(from: location.directory)
        body(&pins)
        EmojiPins.save(pins, to: location.directory)
        buildEmojiBar()
    }

    @objc private func emojiTapped(_ sender: UIButton) {
        guard let emoji = sender.title(for: .normal) else { return }
        if hapticsOn { UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.6) }
        insertPlain(emoji)
        // The strip keeps its order while it is open; the new order shows next time.
        var recent = recentEmoji.filter { $0 != emoji }
        recent.insert(emoji, at: 0)
        recentEmoji = Array(recent.prefix(16))
    }

    private func buildClipsPage() {
        styleCircle(backButton, symbol: "chevron.left", label: "Back to keyboard")
        backButton.addTarget(self, action: #selector(closeClipboard), for: .touchUpInside)

        styleCircle(trashButton, symbol: "trash", label: "Clear history")
        trashButton.showsMenuAsPrimaryAction = true
        trashButton.menu = UIMenu(
            title: "Favorites and snippets are kept.",
            children: [
                UIAction(title: "Clear History", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                    self?.mutate { $0.clearUnpinned() }
                },
            ])

        tabControl.selectedSegmentIndex = 0
        tabControl.addTarget(self, action: #selector(tabChanged), for: .valueChanged)
        tabControl.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let header = UIStackView(arrangedSubviews: [backButton, tabControl, trashButton])
        header.axis = .horizontal
        header.alignment = .center
        header.spacing = 10
        header.isLayoutMarginsRelativeArrangement = true
        header.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8)
        header.translatesAutoresizingMaskIntoConstraints = false
        clipsPage.addSubview(header)

        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "clip")
        tableView.register(UITableViewHeaderFooterView.self, forHeaderFooterViewReuseIdentifier: "header")
        tableView.dataSource = self
        tableView.delegate = self
        tableView.backgroundColor = .clear
        tableView.sectionHeaderTopPadding = 2
        tableView.estimatedRowHeight = 52
        tableView.rowHeight = UITableView.automaticDimension
        tableView.contentInset.bottom = 6
        tableView.translatesAutoresizingMaskIntoConstraints = false
        clipsPage.addSubview(tableView)

        accessNote.font = .preferredFont(forTextStyle: .footnote)
        accessNote.textColor = .secondaryLabel
        accessNote.textAlignment = .center
        accessNote.numberOfLines = 2
        accessNote.translatesAutoresizingMaskIntoConstraints = false
        clipsPage.addSubview(accessNote)

        let headerHeight = header.heightAnchor.constraint(equalToConstant: Self.toolbarHeight)
        toolbarHeightConstraints.append(headerHeight)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: clipsPage.topAnchor),
            header.leadingAnchor.constraint(equalTo: clipsPage.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: clipsPage.trailingAnchor),
            headerHeight,
            accessNote.topAnchor.constraint(equalTo: header.bottomAnchor),
            accessNote.leadingAnchor.constraint(equalTo: clipsPage.leadingAnchor, constant: 16),
            accessNote.trailingAnchor.constraint(equalTo: clipsPage.trailingAnchor, constant: -16),
            tableView.topAnchor.constraint(equalTo: accessNote.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: clipsPage.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: clipsPage.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: clipsPage.bottomAnchor),
        ])
    }

    // MARK: Menu

    private func makeMenu() -> UIMenu {
        let open = UIMenu(options: .displayInline, children: [
            UIAction(title: "Clipboard", image: UIImage(systemName: "list.clipboard")) { [weak self] _ in
                self?.showClips(tab: 0)
            },
            UIAction(title: "Favorites", image: UIImage(systemName: "star")) { [weak self] _ in
                self?.showClips(tab: 1)
            },
            UIAction(title: "Snippets", image: UIImage(systemName: "text.badge.star")) { [weak self] _ in
                self?.showClips(tab: 2)
            },
            UIAction(title: "Choose Emoji", image: UIImage(systemName: "face.smiling")) { [weak self] _ in
                self?.openEmojiPicker()
            },
        ])
        func toggle(_ title: String, _ symbol: String, _ isOn: Bool,
                    _ set: @escaping (KeyboardViewController, Bool) -> Void) -> UIAction {
            UIAction(title: title, image: UIImage(systemName: symbol), state: isOn ? .on : .off) { [weak self] _ in
                guard let self = self else { return }
                set(self, !isOn)
                self.applySettings()
            }
        }
        let options = UIMenu(title: "Keyboard", image: UIImage(systemName: "keyboard"), children: [
            toggle("Number Row", "textformat.123", numberRowOn) { $0.numberRowOn = $1 },
            toggle("Key Symbols", "character.textbox", hintsOn) { $0.hintsOn = $1 },
            toggle("Language Key", "globe", languageKeyOn) { $0.languageKeyOn = $1 },
            toggle("Recent Emoji", "clock", recentEmojiOn) { $0.recentEmojiOn = $1 },
            toggle("Clipboard Logging", "list.clipboard", loggingOn) { $0.loggingOn = $1 },
            toggle("Auto-Correction", "textformat.abc.dottedunderline", autocorrectOn) { $0.autocorrectOn = $1 },
            toggle("Key Clicks", "speaker.wave.2", clicksOn) { $0.clicksOn = $1 },
            toggle("Haptic Feedback", "hand.tap", hapticsOn) { $0.hapticsOn = $1 },
        ])
        let rowChoices: [(String, String)] = [
            ("@  ?  .", "@?."), (",  .", ",."), (".  ,  ?  !", ".,?!"), ("@  .", "@."),
            ("؟  ،  .", "؟،."), ("None", ""),
        ]
        var rowActions = rowChoices.map { title, keys in
            UIAction(title: title, state: style.bottomKeys == keys ? .on : .off) { [weak self] _ in
                guard let self = self else { return }
                self.style.bottomKeys = keys
                self.style.save(to: self.location.directory)
                self.applySettings()
            }
        }
        if !rowChoices.contains(where: { $0.1 == style.bottomKeys }) {
            // A custom set typed in the app's settings.
            rowActions.insert(UIAction(title: style.bottomKeys.map(String.init).joined(separator: "  "),
                                       state: .on) { _ in }, at: 0)
        }
        let bottomRow = UIMenu(title: "Bottom Row Keys", image: UIImage(systemName: "keyboard.badge.ellipsis"),
                               children: rowActions)
        func saveStyle() {
            style.save(to: location.directory)
            applySettings()
        }
        let lighting = UIMenu(title: "RGB Lighting", image: UIImage(systemName: "light.max"),
                              options: .singleSelection, children: KeyboardStyle.Lighting.allCases.map { mode in
            UIAction(title: mode.title, state: style.lighting == mode ? .on : .off) { [weak self] _ in
                self?.style.lighting = mode
                saveStyle()
            }
        })
        let cover = UIMenu(title: "RGB Covers", image: UIImage(systemName: "square.on.square"),
                           options: .singleSelection, children: KeyboardStyle.LightingCover.allCases.map { mode in
            UIAction(title: mode.title, state: style.lightingCover == mode ? .on : .off) { [weak self] _ in
                self?.style.lightingCover = mode
                saveStyle()
            }
        })
        let split = UIMenu(title: "Split Keyboard", image: UIImage(systemName: "rectangle.split.2x1"),
                           options: .singleSelection, children: KeyboardStyle.Split.allCases.map { mode in
            UIAction(title: mode.title, state: style.split == mode ? .on : .off) { [weak self] _ in
                self?.style.split = mode
                saveStyle()
            }
        })
        let look = UIMenu(options: .displayInline, children: [
            UIAction(title: "Preset Gallery", image: UIImage(systemName: "square.grid.2x2")) { [weak self] _ in
                self?.openPresetGallery()
            },
            UIAction(title: "Adjust Sizes and Colours", image: UIImage(systemName: "slider.horizontal.3")) { [weak self] _ in
                self?.openAdjust()
            },
            lighting,
            cover,
            split,
            bottomRow,
            UIAction(title: arabicOn ? "Switch to English" : "Switch to Arabic",
                     image: UIImage(systemName: "character.bubble")) { [weak self] _ in
                self?.typingToggleLanguage()
            },
        ])
        return UIMenu(children: [open, look, options])
    }

    // MARK: Switching between keys and clips

    @objc private func openClipboard() {
        showClips(tab: tabControl.selectedSegmentIndex)
    }

    private func showClips(tab: Int) {
        if !clipsBuilt {
            clipsBuilt = true
            buildClipsPage()
            updateHeight()
            accessNote.text = hasFullAccess ? nil : Self.accessText
        }
        tabControl.selectedSegmentIndex = tab
        applyRows()
        showingClips = true
        showingEmojiPicker = false
        applyMode(animated: true)
        captureIfNeeded()
    }

    @objc private func closeClipboard() {
        showingClips = false
        applyMode(animated: true)
    }

    private func applyMode(animated: Bool) {
        let change = {
            self.typingPage.isHidden = self.showingClips || self.showingEmojiPicker || self.showingGallery
            self.presetGallery?.isHidden = !self.showingGallery
            self.emojiKeys?.isHidden = !self.showingEmojiKeys
            if self.showingEmojiKeys { self.typingPage.isHidden = true }
            self.clipsPage.isHidden = !self.showingClips
            self.emojiPicker?.isHidden = !self.showingEmojiPicker
        }
        guard animated else { return change() }
        UIView.transition(with: view, duration: 0.18,
                          options: [.transitionCrossDissolve, .allowUserInteraction], animations: change)
    }

    @objc private func tabChanged() {
        applyRows()
        if !activeSections.isEmpty {
            tableView.scrollToRow(at: IndexPath(row: 0, section: 0), at: .top, animated: false)
        }
    }

    // MARK: Inserting clips

    private func insertClip(_ entry: ClipDigestEntry) {
        let finish: (String) -> Void = { [weak self] text in
            guard let self = self else { return }
            self.lastOwnEdit = CACurrentMediaTime()
            self.textDocumentProxy.insertText(text)
            self.currentWord = ""
            self.typedTail = String(text.suffix(4))
            self.updateShift()
            self.scheduleSuggestions()
        }
        guard entry.truncated else { return finish(entry.text) }
        // Long clip: its digest text is shortened, so fetch the full text first.
        ioQueue.async { [weak self] in
            guard let self = self else { return }
            let full = self.store.fullText(for: entry.id) ?? entry.text
            DispatchQueue.main.async { finish(full) }
        }
    }

    @objc private func pasteTapped() {
        if hasFullAccess, let text = UIPasteboard.general.string, !text.isEmpty {
            lastOwnEdit = CACurrentMediaTime()
            textDocumentProxy.insertText(text)
            currentWord = ""
            typedTail = String(text.suffix(4))
            updateShift()
            scheduleSuggestions()
        } else if let newest = snapshot.entries.first(where: { !$0.pinned }) ?? snapshot.entries.first {
            insertClip(newest)
        }
    }

    // MARK: The text field

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        // Our own keystrokes already updated everything; only outside changes need a fresh read.
        guard CACurrentMediaTime() - lastOwnEdit > 0.3 else { return }
        readField()
    }

    override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        guard CACurrentMediaTime() - lastOwnEdit > 0.3 else { return }
        readField()
    }

    /// Reads the field's settings and the text before the cursor, then updates shift,
    /// the return key and suggestions. This talks to the host app, so it never runs per keystroke.
    private func readField() {
        let proxy = textDocumentProxy
        autocapType = proxy.autocapitalizationType ?? .sentences
        switch proxy.keyboardType ?? .default {
        case .URL, .emailAddress, .webSearch, .twitter, .numberPad, .phonePad, .decimalPad,
             .asciiCapableNumberPad, .namePhonePad:
            fieldAllowsCorrection = false
        default:
            fieldAllowsCorrection = proxy.autocorrectionType != .no
        }
        switch proxy.returnKeyType ?? .default {
        case .go, .next, .continue, .route, .join:
            typingView.setReturn(symbol: "arrow.right", prominent: true)
        case .send:
            typingView.setReturn(symbol: "arrow.up", prominent: true)
        case .search, .google, .yahoo:
            typingView.setReturn(symbol: "magnifyingglass", prominent: true)
        case .done:
            typingView.setReturn(symbol: "checkmark", prominent: true)
        default:
            typingView.setReturn(symbol: "return", prominent: false)
        }
        let before = proxy.documentContextBeforeInput ?? ""
        typedTail = String(before.suffix(4))
        currentWord = String(before.reversed().prefix { Self.isWordCharacter($0) }.reversed())
        updateShift()
        scheduleSuggestions()
    }

    private static func isWordCharacter(_ c: Character) -> Bool {
        c.isLetter || c.isNumber || c == "'" || c == "’"
    }

    private func updateShift() {
        typingView.setAutoShift(wantsShift(after: typedTail))
    }

    /// Whether the next letter should be a capital, given the text before the cursor.
    /// An empty string means the start of the field or of a line, so shift goes on.
    private func wantsShift(after before: String) -> Bool {
        let afterSpace = before.last?.isWhitespace ?? true
        switch autocapType {
        case .none:
            return false
        case .allCharacters:
            return true
        case .words:
            return afterSpace
        default:
            let trimmed = before.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasSuffix("\n") { return true }
            guard let last = trimmed.last else { return false }
            return afterSpace && ".!?".contains(last)
        }
    }

    // MARK: Auto-correction and suggestions

    /// The replacement space should make for `word`, if any.
    private func correction(for word: String) -> String? {
        // The dictionary is English, so Arabic typing is left exactly as typed.
        guard autocorrectOn, fieldAllowsCorrection, !arabicOn, !word.isEmpty else { return nil }
        if let cached = cachedFix, cached.word == word { return cached.fix }
        // Typed faster than the background lookup: work it out now.
        return Self.fix(for: word, checker: checker, language: checkerLanguage, replacements: replacements)
    }

    private static func fix(for word: String, checker: UITextChecker, language: String,
                            replacements: [String: String]) -> String? {
        let lower = word.lowercased()
        if let replacement = replacements[lower], replacement != word { return replacement }
        if let fix = quickFixes[lower] { return word == lower ? fix : nil }
        // Leave names, acronyms and anything with digits alone.
        guard word.count >= 3, word.allSatisfy({ $0.isLetter }),
              word.dropFirst().allSatisfy({ $0.isLowercase }) else { return nil }
        let range = NSRange(location: 0, length: (word as NSString).length)
        let miss = checker.rangeOfMisspelledWord(in: word, range: range, startingAt: 0,
                                                 wrap: false, language: language)
        guard miss.location != NSNotFound,
              let best = checker.guesses(forWordRange: range, in: word, language: language)?.first,
              !best.contains(" ") else { return nil }
        // Only small slips: one letter off, or two in a long word.
        guard editDistance(lower, best.lowercased()) <= (word.count >= 7 ? 2 : 1) else { return nil }
        return matchCase(best, like: word)
    }

    /// Other words to offer for `word`: spelling guesses first, then completions.
    private static func candidates(for word: String, excluding fix: String?, checker: UITextChecker,
                                   language: String) -> [String] {
        guard word.allSatisfy({ $0.isLetter || $0 == "'" }) else { return [] }
        var seen: Set<String> = [word.lowercased()]
        if let fix = fix { seen.insert(fix.lowercased()) }
        let range = NSRange(location: 0, length: (word as NSString).length)
        let miss = checker.rangeOfMisspelledWord(in: word, range: range, startingAt: 0,
                                                 wrap: false, language: language)
        let guesses = miss.location == NSNotFound ? [] :
            (checker.guesses(forWordRange: range, in: word, language: language) ?? [])
        let completions = checker.completions(forPartialWordRange: range, in: word, language: language) ?? []
        var out: [String] = []
        for candidate in guesses + completions where out.count < 2 {
            let lower = candidate.lowercased()
            guard !seen.contains(lower), !candidate.contains(" ") else { continue }
            seen.insert(lower)
            out.append(matchCase(candidate, like: word))
        }
        return out
    }

    private static func matchCase(_ word: String, like typed: String) -> String {
        guard let first = typed.first, first.isUppercase else { return word }
        if typed.count > 1 && typed.allSatisfy({ !$0.isLetter || $0.isUppercase }) { return word.uppercased() }
        return word.prefix(1).uppercased() + word.dropFirst()
    }

    /// Edit distance that counts a swap of two neighbouring letters as one slip.
    private static func editDistance(_ a: String, _ b: String) -> Int {
        let x = Array(a), y = Array(b)
        if x.isEmpty { return y.count }
        if y.isEmpty { return x.count }
        var d = Array(repeating: Array(repeating: 0, count: y.count + 1), count: x.count + 1)
        for i in 0...x.count { d[i][0] = i }
        for j in 0...y.count { d[0][j] = j }
        for i in 1...x.count {
            for j in 1...y.count {
                let cost = x[i - 1] == y[j - 1] ? 0 : 1
                d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + cost)
                if i > 1, j > 1, x[i - 1] == y[j - 2], x[i - 2] == y[j - 1] {
                    d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1)
                }
            }
        }
        return d[x.count][y.count]
    }

    /// Works out suggestions for the word being typed. The dictionary runs on a
    /// background queue, so key presses never wait for it.
    private func scheduleSuggestions() {
        suggestGeneration += 1
        let generation = suggestGeneration
        let word = currentWord
        guard !word.isEmpty else {
            cachedFix = nil
            showSuggestions(word: "", fix: nil, others: [])
            return
        }
        guard !arabicOn else {
            cachedFix = (word, nil)
            showSuggestions(word: word, fix: nil, others: [])
            return
        }
        let allowFix = autocorrectOn && fieldAllowsCorrection
        let language = checkerLanguage
        let replacements = self.replacements
        suggestQueue.async { [weak self] in
            guard let self = self else { return }
            let checker = self.backgroundChecker
            let fix = allowFix
                ? Self.fix(for: word, checker: checker, language: language, replacements: replacements) : nil
            let others = Self.candidates(for: word, excluding: fix, checker: checker, language: language)
            DispatchQueue.main.async {
                guard generation == self.suggestGeneration else { return }   // the word has moved on
                self.cachedFix = (word, fix)
                self.showSuggestions(word: word, fix: fix, others: others)
            }
        }
    }

    private func showSuggestions(word: String, fix: String?, others: [String]) {
        var next: [Suggestion] = []
        if word.isEmpty {
            // Nothing being typed: offer the two most recent clips.
            for (i, entry) in snapshot.entries.enumerated() where !entry.pinned && next.count < 2 {
                if !entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    next.append(.clip(i))
                }
            }
        } else {
            next.append(.keep(word))
            if let fix = fix { next.append(.word(fix, autocorrect: true)) }
            // Two wide slots read better than three cramped ones between the fixed buttons.
            for other in others where next.count < 2 { next.append(.word(other, autocorrect: false)) }
        }
        suggestions = next
        renderSuggestions()
    }

    private func renderSuggestions() {
        for (i, button) in suggestionButtons.enumerated() {
            var config = button.configuration ?? .plain()
            var title = ""
            var highlighted = false
            if i < suggestions.count {
                switch suggestions[i] {
                case .keep(let word):
                    // Quoted only when space would change it, as on the system keyboard.
                    let willChange = suggestions.contains {
                        if case .word(_, true) = $0 { return true }
                        return false
                    }
                    title = willChange ? "“\(word)”" : word
                case .word(let word, let autocorrect):
                    title = word
                    highlighted = autocorrect
                case .clip(let index):
                    let flat = snapshot.views.indices.contains(index)
                        ? snapshot.views[index].text.replacingOccurrences(of: "\n", with: " ")
                        : ""
                    title = flat.count > 18 ? String(flat.prefix(18)) + "…" : flat
                }
            }
            var attributes = AttributeContainer()
            attributes.font = UIFont.systemFont(ofSize: 15, weight: highlighted ? .semibold : .regular)
            config.attributedTitle = AttributedString(title, attributes: attributes)
            config.background.backgroundColor = highlighted ? UIColor.label.withAlphaComponent(0.1) : .clear
            button.configuration = config
            button.isEnabled = !title.isEmpty
            button.isHidden = i >= suggestions.count
        }
        for (i, divider) in suggestionDividers.enumerated() {
            divider.isHidden = i + 1 >= suggestions.count
        }
    }

    @objc private func suggestionTapped(_ sender: UIButton) {
        guard sender.tag < suggestions.count else { return }
        switch suggestions[sender.tag] {
        case .keep(let word):
            replaceCurrentWord(with: word)
            insertPlain(" ")
        case .word(let word, _):
            replaceCurrentWord(with: word)
            insertPlain(" ")
        case .clip(let index):
            guard snapshot.entries.indices.contains(index) else { return }
            insertClip(snapshot.entries[index])
        }
    }

    private func replaceCurrentWord(with word: String) {
        let proxy = textDocumentProxy
        lastOwnEdit = CACurrentMediaTime()
        for _ in 0..<currentWord.count { proxy.deleteBackward() }
        proxy.insertText(word)
        currentWord = word
        typedTail = String((typedTail + word).suffix(4))
    }

    /// Types text with no correction, then refreshes shift and suggestions.
    private func insertPlain(_ text: String) {
        lastOwnEdit = CACurrentMediaTime()
        textDocumentProxy.insertText(text)
        typedTail = String((typedTail + text).suffix(4))
        if text.allSatisfy(Self.isWordCharacter) {
            currentWord += text
        } else {
            currentWord = ""
        }
        updateShift()
        scheduleSuggestions()
    }

    private func autocorrectCurrentWord() {
        guard let fix = correction(for: currentWord), fix != currentWord else { return }
        replaceCurrentWord(with: fix)
    }

    // MARK: Delete

    private func deleteOnce() {
        lastOwnEdit = CACurrentMediaTime()
        textDocumentProxy.deleteBackward()
        if !currentWord.isEmpty { currentWord.removeLast() }
        if !typedTail.isEmpty { typedTail.removeLast() }
    }

    /// After a long hold, delete goes a word at a time, as on the system keyboard.
    private func deleteWord() {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let spaces = before.reversed().prefix { $0.isWhitespace }.count
        let word = before.reversed().dropFirst(spaces).prefix { !$0.isWhitespace }.count
        let count = max(1, min(spaces + word, 60))
        lastOwnEdit = CACurrentMediaTime()
        for _ in 0..<count { textDocumentProxy.deleteBackward() }
        currentWord = ""
        typedTail = ""
    }

    private func startDeleting() {
        stopDeleting()
        deleteOnce()
        deleteRepeats = 0
        deleteDelayTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.repeatDelete()
            }
        }
    }

    private func repeatDelete() {
        deleteRepeatTimer?.invalidate()
        let wordMode = deleteRepeats >= 14
        deleteRepeatTimer = Timer.scheduledTimer(withTimeInterval: wordMode ? 0.2 : 0.085, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self = self else { return }
                self.deleteRepeats += 1
                if self.deleteRepeats >= 14 {
                    self.deleteWord()
                    if !wordMode { self.repeatDelete() }   // switch to the slower word pace once
                } else {
                    self.deleteOnce()
                }
            }
        }
    }

    private func stopDeleting() {
        deleteDelayTimer?.invalidate()
        deleteDelayTimer = nil
        deleteRepeatTimer?.invalidate()
        deleteRepeatTimer = nil
    }
}

// MARK: - Typing keys

extension KeyboardViewController: TypingViewDelegate {

    func typingInsert(_ text: String) {
        // Punctuation ends a word, so it corrects the word first, as on the system keyboard.
        if ",.!?;:".contains(text) { autocorrectCurrentWord() }
        insertPlain(text)
    }

    func typingSpace() {
        let now = CACurrentMediaTime()
        let quick = now - lastSpaceTime < 0.7
        lastSpaceTime = now
        // Two quick spaces after a word become a full stop.
        if quick, typedTail.hasSuffix(" "),
           let previous = typedTail.dropLast().last, previous.isLetter || previous.isNumber {
            lastOwnEdit = now
            textDocumentProxy.deleteBackward()
            typedTail.removeLast()
            insertPlain(". ")
            lastSpaceTime = 0
            return
        }
        autocorrectCurrentWord()
        insertPlain(" ")
    }

    func typingDeleteBegan() {
        startDeleting()
    }

    func typingDeleteEnded() {
        stopDeleting()
        // One read after the finger lifts puts the word and shift right again.
        lastOwnEdit = 0
        readField()
    }

    func typingReturn() {
        autocorrectCurrentWord()
        insertPlain("\n")
    }

    func typingMoveCursor(by offset: Int) {
        lastOwnEdit = CACurrentMediaTime()
        textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
    }

    func typingMoveCursor(byWords count: Int) {
        let proxy = textDocumentProxy
        var offset = 0
        if count < 0 {
            let before = Array(proxy.documentContextBeforeInput ?? "")
            var i = before.count
            for _ in 0..<(-count) {
                while i > 0, !Self.isWordCharacter(before[i - 1]) { i -= 1 }
                while i > 0, Self.isWordCharacter(before[i - 1]) { i -= 1 }
            }
            offset = -String(before[i...]).utf16.count
        } else {
            let after = Array(proxy.documentContextAfterInput ?? "")
            var i = 0
            for _ in 0..<count {
                while i < after.count, !Self.isWordCharacter(after[i]) { i += 1 }
                while i < after.count, Self.isWordCharacter(after[i]) { i += 1 }
            }
            offset = String(after[..<i]).utf16.count
        }
        // At the edge of what the app reports, step one character so the drag can carry on.
        if offset == 0 { offset = count < 0 ? -1 : 1 }
        lastOwnEdit = CACurrentMediaTime()
        proxy.adjustTextPosition(byCharacterOffset: offset)
    }

    func typingReplaceLast(with text: String) {
        deleteOnce()
        typingInsert(text)
    }

    func typingShowEmoji() {
        let panel: EmojiPickerView
        if let existing = emojiKeys {
            panel = existing
            panel.refresh()
        } else {
            panel = EmojiPickerView(directory: location.directory, headerHeight: 42, typing: true)
            panel.isHidden = true
            panel.onType = { [weak self] emoji in self?.insertPlain(emoji) }
            panel.onDelete = { [weak self] in
                self?.deleteOnce()
                self?.updateShift()
            }
            panel.onDone = { [weak self] in
                self?.showingEmojiKeys = false
                self?.applyMode(animated: true)
            }
            panel.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(panel)
            NSLayoutConstraint.activate([
                panel.topAnchor.constraint(equalTo: view.topAnchor, constant: Self.topPadding),
                panel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                panel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                panel.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -Self.bottomPadding),
            ])
            emojiKeys = panel
        }
        panel.hapticsOn = hapticsOn
        showingClips = false
        showingEmojiPicker = false
        showingGallery = false
        showingEmojiKeys = true
        applyMode(animated: true)
    }

    func typingToggleLanguage() {
        arabicOn.toggle()
        typingView.arabic = arabicOn
        menuButton.menu = makeMenu()
        currentWord = ""
        cachedFix = nil
        scheduleSuggestions()
    }

    func typingCursorMoveEnded() {
        lastOwnEdit = 0
        readField()
    }
}

// MARK: - Clip list

extension KeyboardViewController: UITableViewDataSource, UITableViewDelegate {

    /// Maps a table position (section, row) to an index into `snapshot.entries`.
    private func index(at indexPath: IndexPath) -> Int? {
        guard indexPath.section < activeSections.count,
              indexPath.row < activeSections[indexPath.section].indices.count else { return nil }
        return activeSections[indexPath.section].indices[indexPath.row]
    }

    private static let cardColor = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.14) : UIColor(white: 1, alpha: 0.85)
    }
    private static let pressedCardColor = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.28) : UIColor(white: 0.85, alpha: 1)
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        activeSections.count
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        activeSections[section].indices.count
    }

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        let header = tableView.dequeueReusableHeaderFooterView(withIdentifier: "header")
        var content = UIListContentConfiguration.groupedHeader()
        content.text = activeSections[section].title
        header?.contentConfiguration = content
        return header
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "clip", for: indexPath)
        guard let i = index(at: indexPath) else { return cell }
        let row = snapshot.views[i]

        var content = UIListContentConfiguration.cell()
        content.text = row.text
        content.textProperties.numberOfLines = 3
        content.textProperties.font = .systemFont(ofSize: 16)
        content.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 11, leading: 16, bottom: 11, trailing: 16)
        cell.contentConfiguration = content

        if row.pinned || row.snippet {
            let image = UIImageView(image: UIImage(systemName: row.pinned ? "star.fill" : "text.badge.star"))
            image.tintColor = row.pinned ? .systemYellow : .systemIndigo
            image.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 13)
            cell.accessoryView = image
        } else {
            cell.accessoryView = nil
        }
        cell.configurationUpdateHandler = { cell, state in
            var background = UIBackgroundConfiguration.listGroupedCell().updated(for: state)
            background.backgroundColor = state.isHighlighted || state.isSelected
                ? Self.pressedCardColor : Self.cardColor
            cell.backgroundConfiguration = background
        }
        return cell
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate && pendingReload { applyRows() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        if pendingReload { applyRows() }
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard let i = index(at: indexPath) else { return }
        insertClip(snapshot.entries[i])
        closeClipboard()
    }

    func tableView(_ tableView: UITableView,
                   trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard let i = index(at: indexPath) else { return nil }
        let item = snapshot.entries[i]

        let delete = UIContextualAction(style: .destructive, title: nil) { [weak self] _, _, done in
            self?.mutate { $0.remove(id: item.id) }
            done(true)
        }
        delete.image = UIImage(systemName: "trash")
        let favorite = UIContextualAction(style: .normal, title: nil) { [weak self] _, _, done in
            self?.mutate { $0.togglePin(id: item.id) }
            done(true)
        }
        favorite.image = UIImage(systemName: item.pinned ? "star.slash" : "star")
        favorite.backgroundColor = .systemYellow
        let snippet = UIContextualAction(style: .normal, title: nil) { [weak self] _, _, done in
            self?.mutate { $0.toggleSnippet(id: item.id) }
            done(true)
        }
        snippet.image = UIImage(systemName: "text.badge.star")
        snippet.backgroundColor = .systemIndigo
        return UISwipeActionsConfiguration(actions: [delete, favorite, snippet])
    }

    func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath,
                   point: CGPoint) -> UIContextMenuConfiguration? {
        guard let i = index(at: indexPath) else { return nil }
        let item = snapshot.entries[i]
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            var actions: [UIMenuElement] = [
                UIAction(title: "Insert", image: UIImage(systemName: "text.insert")) { _ in
                    self?.insertClip(item)
                    self?.closeClipboard()
                },
                UIAction(title: item.pinned ? "Remove from Favorites" : "Add to Favorites",
                         image: UIImage(systemName: item.pinned ? "star.slash" : "star")) { _ in
                    self?.mutate { $0.togglePin(id: item.id) }
                },
                UIAction(title: item.snippet == true ? "Remove from Snippets" : "Save as Snippet",
                         image: UIImage(systemName: "text.badge.star")) { _ in
                    self?.mutate { $0.toggleSnippet(id: item.id) }
                },
            ]
            if self?.hasFullAccess == true {
                actions.insert(UIAction(title: "Copy", image: UIImage(systemName: "doc.on.doc")) { _ in
                    UIPasteboard.general.string = item.text
                }, at: 1)
            }
            let delete = UIAction(title: "Delete", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in
                self?.mutate { $0.remove(id: item.id) }
            }
            return UIMenu(children: [UIMenu(options: .displayInline, children: actions),
                                     UIMenu(options: .displayInline, children: [delete])])
        }
    }
}
