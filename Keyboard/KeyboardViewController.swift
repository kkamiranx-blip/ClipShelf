import UIKit

/// The ClipShelf keyboard: a full typing keyboard with a clips key where the
/// stock keyboard keeps dictation. That key swaps the letters for the clip list.
/// Tapping a clip types that text at the cursor through the text document proxy,
/// which is ordinary keyboard input, so inserting never raises a paste prompt.
/// (Reading the clipboard to log it is a separate matter: iOS may ask once.)
final class KeyboardViewController: UIInputViewController {

    private static let cellID = "clip"
    private static let panelHeight: CGFloat = 290
    /// Five rows of keys at about the stock keyboard's row height.
    private static let typingHeight: CGFloat = 262
    private static let compactPanelHeight: CGFloat = 190
    /// Characters read from each clip to build its heading and preview. Only
    /// this much is ever shown in the keyboard, so the rest is never processed.
    private static let previewLength = 140
    /// Characters of the first line shown as the heading.
    private static let headingLength = 60
    /// Characters of the following text shown as the preview line.
    private static let previewShown = 80
    /// The keyboard only renders the most recent clips to stay inside its
    /// small memory budget; the app still shows the full history.
    private static let displayLimit = 60

    private let location = SharedContainer.resolve()
    private lazy var store = ClipStore(directory: location.directory)
    /// All disk reads and writes run here, never on the main thread, so the
    /// list stays scrollable while the history loads or saves.
    private let ioQueue = DispatchQueue(label: "app.clipshelf.keyboard.io", qos: .userInitiated)

    /// One titled group of rows, such as Favourites or Today. `indices` point into `Snapshot.entries`.
    private struct ClipSection {
        let title: String
        var indices: [Int]
    }

    /// What one row shows. Built on the background queue, so scrolling only assigns it.
    private struct RowView {
        let heading: String
        let secondary: NSAttributedString
        let pinned: Bool
    }

    /// Everything the table needs, built off the main thread.
    private struct Snapshot {
        var entries: [ClipDigestEntry] = []
        var views: [RowView] = []
        var sections: [ClipSection] = []
        /// The same rows, favourites only.
        var favoriteSections: [ClipSection] = []
        var snippetSections: [ClipSection] = []
    }

    private var snapshot = Snapshot()

    private var pollTimer: Timer?
    private var deleteDelayTimer: Timer?
    private var deleteRepeatTimer: Timer?
    private var lastPolledChangeCount: Int?
    private var heightConstraint: NSLayoutConstraint?
    private var pendingReload = false

    private let bannerLabel = UILabel()
    private let tabControl = UISegmentedControl(items: ["All", "Favorites", "Snippets"])
    /// Which list the table shows. All lists are built together, so switching is instant.
    private var activeSections: [ClipSection] {
        switch tabControl.selectedSegmentIndex {
        case 1: return snapshot.favoriteSections
        case 2: return snapshot.snippetSections
        default: return snapshot.sections
        }
    }
    private let memoryLabel = UILabel()
    private let emptyLabel = UILabel()
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let globeButton = UIButton(type: .system)
    private let spaceButton = UIButton(type: .system)
    private let deleteButton = UIButton(type: .system)
    private let returnButton = UIButton(type: .system)
    /// In the clip list, this key goes back to the letters.
    private let clipsButton = UIButton(type: .system)
    private let typingView = TypingView()
    private var showingClips = false
    /// Everything that belongs to the clip list, hidden while typing.
    private var clipViews: [UIView] = []
    private var lastSpaceTime: TimeInterval = 0
    /// The last few characters typed here. Some apps report the text before the
    /// cursor late or not at all, and this stops shift from switching on at random.
    private var typedTail = ""
    private var lastOwnEdit: TimeInterval = 0
    private var autocapType: UITextAutocapitalizationType = .sentences

    // MARK: Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        buildInterface()
        _ = store   // force the lazy init on the main thread
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        bannerLabel.isHidden = hasFullAccess
        typedTail = ""
        lastOwnEdit = 0
        updateAutoShift()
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
        // The host app has the field ready by now, so shift is right from the first key.
        updateAutoShift()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        pollTimer?.invalidate()
        pollTimer = nil
        stopDeleting()
    }

    override func viewWillLayoutSubviews() {
        globeButton.isHidden = !needsInputModeSwitchKey
        typingView.showsGlobe = needsInputModeSwitchKey
        updatePanelHeight()
        super.viewWillLayoutSubviews()
    }

    /// iPhone in landscape has a compact height; a 290 pt panel would cover the field.
    private func updatePanelHeight() {
        let regular = showingClips ? Self.panelHeight : Self.typingHeight
        heightConstraint?.constant = traitCollection.verticalSizeClass == .compact
            ? Self.compactPanelHeight : regular
    }

    // MARK: Clipboard capture

    private func startPolling() {
        pollTimer?.invalidate()
        // Scheduled on the main run loop, so the block always runs on the main thread.
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self = self else { return }
                if self.showingClips {
                    self.memoryLabel.text = "Keyboard memory: \(MemoryProbe.footprintText())"
                }
                self.captureIfNeeded()
            }
        }
    }

    /// Logs the clipboard if it changed since anyone last looked. Reading the
    /// clipboard needs Full Access; `changeCount` is checked first so the
    /// contents are only read when there is something new.
    private func captureIfNeeded() {
        guard hasFullAccess else { return }
        let pasteboard = UIPasteboard.general
        let changeCount = pasteboard.changeCount
        guard changeCount != lastPolledChangeCount else { return }
        lastPolledChangeCount = changeCount

        // Read the clipboard on the main thread (it must be foreground), then
        // hand the slow disk work to the background queue.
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

    /// Created once; only ever used on the background queue.
    private static let stamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    /// Builds the row text and groups. Runs on the background queue only.
    /// Pinned clips sort first upstream, so each group is one contiguous run.
    private func makeSnapshot(_ entries: [ClipDigestEntry]) -> Snapshot {
        let calendar = Calendar.current
        let previewAttributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.preferredFont(forTextStyle: .footnote),
            .foregroundColor: UIColor.secondaryLabel,
        ]
        let metaAttributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.preferredFont(forTextStyle: .caption2),
            .foregroundColor: UIColor.tertiaryLabel,
        ]

        var snap = Snapshot(entries: entries)
        for (index, item) in entries.enumerated() {
            // Cut first, so cleanup never scans the whole clip.
            let flat = String(item.text.prefix(Self.previewLength))
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\n", with: " ")
            let heading = flat.count > Self.headingLength
                ? String(flat.prefix(Self.headingLength)) + "…"
                : flat
            let preview = flat.count > Self.headingLength
                ? String(flat.dropFirst(Self.headingLength).prefix(Self.previewShown))
                    .trimmingCharacters(in: .whitespaces)
                : ""

            let kind = item.isURL ? "Link" : "Text"
            let meta = "\(kind) · \(Self.stamp.string(from: item.createdAt))"
            let secondary = NSMutableAttributedString()
            if !preview.isEmpty {
                secondary.append(NSAttributedString(string: preview + "\n", attributes: previewAttributes))
            }
            secondary.append(NSAttributedString(string: meta, attributes: metaAttributes))
            snap.views.append(RowView(heading: heading, secondary: secondary, pinned: item.pinned))

            let title: String
            if item.pinned {
                title = "Favourites"
            } else if calendar.isDateInToday(item.createdAt) {
                title = "Today"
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
        let favouriteRows = entries.indices.filter { entries[$0].pinned }
        if !favouriteRows.isEmpty {
            snap.favoriteSections = [ClipSection(title: "Favourites", indices: favouriteRows)]
        }
        let snippetRows = entries.indices.filter { entries[$0].snippet == true }
        if !snippetRows.isEmpty {
            snap.snippetSections = [ClipSection(title: "Snippets", indices: snippetRows)]
        }
        return snap
    }

    /// Applies a new list, but waits for scrolling to stop so the list never jumps under a finger.
    private func showRows(_ next: Snapshot) {
        guard next.entries != snapshot.entries else { return }   // nothing changed: don't disturb the scroll
        snapshot = next
        if tableView.isDragging || tableView.isDecelerating {
            pendingReload = true                                 // apply once scrolling stops
        } else {
            applyRows()
        }
    }

    private func applyRows() {
        pendingReload = false
        tableView.reloadData()
        tableView.backgroundView = activeSections.isEmpty ? emptyLabel : nil
    }

    // MARK: Interface

    private func buildInterface() {
        bannerLabel.text = "Logging is off. Turn on Allow Full Access in Settings › General › Keyboard › Keyboards › ClipShelf."
        bannerLabel.font = .preferredFont(forTextStyle: .caption1)
        bannerLabel.textColor = .label
        bannerLabel.numberOfLines = 0
        bannerLabel.textAlignment = .center
        bannerLabel.isHidden = true

        emptyLabel.text = "Nothing logged yet.\nCopy something, then open this keyboard."
        emptyLabel.font = .preferredFont(forTextStyle: .footnote)
        emptyLabel.textColor = .secondaryLabel
        emptyLabel.numberOfLines = 0
        emptyLabel.textAlignment = .center

        tableView.register(UITableViewCell.self, forCellReuseIdentifier: Self.cellID)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.backgroundColor = .clear
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 64
        tableView.backgroundView = emptyLabel
        tableView.separatorStyle = .none
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 4, right: 0)

        styleKey(globeButton, symbol: "globe", label: "Next keyboard")
        globeButton.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)

        styleKey(spaceButton, symbol: nil, label: "Space")
        spaceButton.setTitle("space", for: .normal)
        spaceButton.addTarget(self, action: #selector(insertSpace), for: .touchUpInside)

        styleKey(clipsButton, symbol: "keyboard", label: "Letters")
        clipsButton.addTarget(self, action: #selector(showTyping), for: .touchUpInside)

        typingView.delegate = self
        typingView.globeButton.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)

        styleKey(deleteButton, symbol: "delete.left", label: "Delete")
        deleteButton.addTarget(self, action: #selector(startDeleting), for: .touchDown)
        deleteButton.addTarget(self, action: #selector(stopDeleting),
                               for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])

        styleKey(returnButton, symbol: "return", label: "Return")
        returnButton.addTarget(self, action: #selector(insertReturn), for: .touchUpInside)

        let keyRow = UIStackView(arrangedSubviews: [globeButton, spaceButton, clipsButton, deleteButton, returnButton])
        keyRow.axis = .horizontal
        keyRow.spacing = 6

        memoryLabel.font = .monospacedDigitSystemFont(ofSize: 10, weight: .regular)
        memoryLabel.textColor = .secondaryLabel
        memoryLabel.textAlignment = .right
        tabControl.selectedSegmentIndex = 0
        tabControl.addTarget(self, action: #selector(tabChanged), for: .valueChanged)
        let column = UIStackView(arrangedSubviews: [bannerLabel, memoryLabel, tabControl, tableView, keyRow, typingView])
        column.axis = .vertical
        column.spacing = 6
        column.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(column)
        clipViews = [memoryLabel, tabControl, tableView, keyRow]
        applyMode()

        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: view.topAnchor, constant: 6),
            column.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 6),
            column.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -6),
            column.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -6),
            keyRow.heightAnchor.constraint(equalToConstant: 44),
            globeButton.widthAnchor.constraint(equalToConstant: 48),
            deleteButton.widthAnchor.constraint(equalToConstant: 48),
            clipsButton.widthAnchor.constraint(equalToConstant: 48),
            returnButton.widthAnchor.constraint(equalToConstant: 72),
        ])

        let height = view.heightAnchor.constraint(equalToConstant: Self.panelHeight)
        height.priority = UILayoutPriority(999)
        height.isActive = true
        heightConstraint = height
        updatePanelHeight()
    }

    private func styleKey(_ button: UIButton, symbol: String?, label: String) {
        if let symbol = symbol {
            button.setImage(UIImage(systemName: symbol), for: .normal)
        }
        button.tintColor = .label
        button.setTitleColor(.label, for: .normal)
        button.titleLabel?.font = .preferredFont(forTextStyle: .body)
        button.backgroundColor = .tertiarySystemFill
        button.layer.cornerRadius = 7
        button.accessibilityLabel = label
    }

    // MARK: Keys

    @objc private func showTyping() {
        showingClips = false
        applyMode()
        updateAutoShift()
    }

    private func applyMode() {
        for view in clipViews { view.isHidden = !showingClips }
        typingView.isHidden = showingClips
        updatePanelHeight()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        // Our own keystrokes already set shift; only outside changes need a fresh look.
        if CACurrentMediaTime() - lastOwnEdit < 0.25 { return }
        typedTail = ""
        updateAutoShift()
    }

    /// Reads the field's settings and the text before the cursor, then sets shift
    /// and the return key. This talks to the host app, so it never runs per keystroke.
    private func updateAutoShift() {
        let proxy = textDocumentProxy
        autocapType = proxy.autocapitalizationType ?? .sentences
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
        typingView.setAutoShift(wantsShift(after: proxy.documentContextBeforeInput ?? ""))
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

    @objc private func tabChanged() {
        switch tabControl.selectedSegmentIndex {
        case 1: emptyLabel.text = "No favourites yet.\nSwipe a clip and tap Favourite."
        case 2: emptyLabel.text = "No snippets yet.\nSwipe a clip and tap Snippet."
        default: emptyLabel.text = "Nothing logged yet.\nCopy something, then open this keyboard."
        }
        applyRows()
    }

    @objc private func insertSpace() {
        textDocumentProxy.insertText(" ")
    }

    @objc private func insertReturn() {
        textDocumentProxy.insertText("\n")
    }

    @objc private func startDeleting() {
        lastOwnEdit = CACurrentMediaTime()
        textDocumentProxy.deleteBackward()
        stopDeleting()
        deleteDelayTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self = self else { return }
                self.startRepeatingDelete()
            }
        }
    }

    private func startRepeatingDelete() {
        deleteRepeatTimer?.invalidate()
        deleteRepeatTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self = self else { return }
                self.lastOwnEdit = CACurrentMediaTime()
                self.textDocumentProxy.deleteBackward()
            }
        }
    }

    @objc private func stopDeleting() {
        deleteDelayTimer?.invalidate()
        deleteDelayTimer = nil
        deleteRepeatTimer?.invalidate()
        deleteRepeatTimer = nil
    }
}

// MARK: - Typing keys

extension KeyboardViewController: TypingViewDelegate {

    func typingInsert(_ text: String) {
        let proxy = textDocumentProxy
        let now = CACurrentMediaTime()
        lastOwnEdit = now
        if text == " " {
            let quick = now - lastSpaceTime < 0.7
            lastSpaceTime = now
            // Two quick spaces after a word become a full stop, like the stock keyboard.
            if quick, typedTail.hasSuffix(" "),
               let previous = typedTail.dropLast().last, previous.isLetter || previous.isNumber {
                proxy.deleteBackward()
                proxy.insertText(". ")
                typedTail = ". "
                lastSpaceTime = 0
                typingView.setAutoShift(wantsShift(after: typedTail))
                return
            }
        }
        proxy.insertText(text)
        typedTail = String((typedTail + text).suffix(4))
        typingView.setAutoShift(wantsShift(after: typedTail))
    }

    func typingDeleteBegan() {
        startDeleting()
    }

    func typingDeleteEnded() {
        typedTail = ""
        lastOwnEdit = 0
        stopDeleting()
        updateAutoShift()
    }

    func typingReturn() {
        typedTail = "\n"
        lastOwnEdit = CACurrentMediaTime()
        insertReturn()
        typingView.setAutoShift(wantsShift(after: typedTail))
    }

    func typingShowClips() {
        showingClips = true
        applyMode()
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

    func numberOfSections(in tableView: UITableView) -> Int {
        activeSections.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        activeSections[section].title
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        activeSections[section].indices.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: Self.cellID, for: indexPath)
        guard let i = index(at: indexPath) else { return cell }
        let view = snapshot.views[i]

        var content = cell.defaultContentConfiguration()
        content.text = view.heading
        content.textProperties.numberOfLines = 1
        content.textProperties.font = .preferredFont(forTextStyle: .callout)
        content.secondaryAttributedText = view.secondary
        content.secondaryTextProperties.numberOfLines = 2
        content.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8)
        if view.pinned {
            content.image = UIImage(systemName: "star.fill")
            content.imageProperties.tintColor = .systemYellow
        }
        cell.contentConfiguration = content
        // Card look: a rounded tile per clip, with a coloured stripe for its type.
        var background = UIBackgroundConfiguration.clear()
        background.backgroundColor = .tertiarySystemFill
        background.cornerRadius = 12
        background.backgroundInsets = NSDirectionalEdgeInsets(top: 3, leading: 6, bottom: 3, trailing: 6)
        cell.backgroundConfiguration = background
        cell.backgroundColor = .clear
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
        let entry = snapshot.entries[i]
        guard entry.truncated else {
            textDocumentProxy.insertText(entry.text)
            return
        }
        // Long clip: its digest text is shortened, so fetch the full text first.
        ioQueue.async { [weak self] in
            guard let self = self else { return }
            let full = self.store.fullText(for: entry.id) ?? entry.text
            DispatchQueue.main.async { self.textDocumentProxy.insertText(full) }
        }
    }

    func tableView(_ tableView: UITableView,
                   trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard let i = index(at: indexPath) else { return nil }
        let item = snapshot.entries[i]

        let delete = UIContextualAction(style: .destructive, title: "Delete") { [weak self] _, _, done in
            guard let self = self else { return done(false) }
            self.mutate { $0.remove(id: item.id) }
            done(true)
        }
        let snippet = UIContextualAction(style: .normal, title: item.snippet == true ? "Unsnippet" : "Snippet") { [weak self] _, _, done in
            guard let self = self else { return done(false) }
            self.mutate { $0.toggleSnippet(id: item.id) }
            done(true)
        }
        snippet.backgroundColor = .systemIndigo
        let favourite = UIContextualAction(style: .normal, title: item.pinned ? "Unfavourite" : "Favourite") { [weak self] _, _, done in
            guard let self = self else { return done(false) }
            self.mutate { $0.togglePin(id: item.id) }
            done(true)
        }
        favourite.backgroundColor = .systemYellow
        return UISwipeActionsConfiguration(actions: [delete, favourite, snippet])
    }
}
