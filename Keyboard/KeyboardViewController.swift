import UIKit

/// The ClipShelf keyboard: a panel of logged copies instead of letter keys.
/// Tapping a row types that text at the cursor through the text document proxy,
/// which is ordinary keyboard input, so inserting never raises a paste prompt.
/// (Reading the clipboard to log it is a separate matter: iOS may ask once.)
final class KeyboardViewController: UIInputViewController {

    private static let cellID = "clip"
    private static let panelHeight: CGFloat = 290
    private static let compactPanelHeight: CGFloat = 190
    private static let previewLength = 240
    /// The keyboard only renders the most recent clips to stay inside its
    /// small memory budget; the app still shows the full history.
    private static let displayLimit = 60

    private let location = SharedContainer.resolve()
    private lazy var store = ClipStore(directory: location.directory)
    /// All disk reads and writes run here, never on the main thread, so the
    /// list stays scrollable while the history loads or saves.
    private let ioQueue = DispatchQueue(label: "app.clipshelf.keyboard.io", qos: .userInitiated)
    private var rows: [ClipDigestEntry] = []
    /// Display strings, built off the main thread so scrolling only assigns them.
    private var views: [RowView] = []
    private struct RowView: Equatable {
        let title: String
        let subtitle: String
        let pinned: Bool
    }

    private var pollTimer: Timer?
    private var deleteDelayTimer: Timer?
    private var deleteRepeatTimer: Timer?
    private var lastPolledChangeCount: Int?
    private var heightConstraint: NSLayoutConstraint?
    private var pendingReload = false

    private let bannerLabel = UILabel()
    private let memoryLabel = UILabel()
    private let emptyLabel = UILabel()
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let globeButton = UIButton(type: .system)
    private let spaceButton = UIButton(type: .system)
    private let deleteButton = UIButton(type: .system)
    private let returnButton = UIButton(type: .system)

    private let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter
    }()

    // MARK: Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        buildInterface()
        _ = store   // force the lazy init on the main thread
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        bannerLabel.isHidden = hasFullAccess
        // Read only the small digest, off the main thread, so the keyboard opens
        // immediately however large the full history has grown.
        ioQueue.async { [weak self] in
            guard let self = self else { return }
            let digest = self.store.loadDigest()
            let entries = Array(digest.items.prefix(Self.displayLimit))
            let views = self.makeViews(entries)
            DispatchQueue.main.async {
                self.lastPolledChangeCount = digest.lastSeenChangeCount
                self.showRows(entries, views)
                self.startPolling()
                self.captureIfNeeded()   // no-op unless a new copy appeared since
            }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        pollTimer?.invalidate()
        pollTimer = nil
        stopDeleting()
    }

    override func viewWillLayoutSubviews() {
        globeButton.isHidden = !needsInputModeSwitchKey
        updatePanelHeight()
        super.viewWillLayoutSubviews()
    }

    /// iPhone in landscape has a compact height; a 290 pt panel would cover the field.
    private func updatePanelHeight() {
        heightConstraint?.constant = traitCollection.verticalSizeClass == .compact
            ? Self.compactPanelHeight : Self.panelHeight
    }

    // MARK: Clipboard capture

    private func startPolling() {
        pollTimer?.invalidate()
        // Scheduled on the main run loop, so the block always runs on the main thread.
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self = self else { return }
                self.memoryLabel.text = "Keyboard memory: \(MemoryProbe.footprintText())"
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
            let next = result.digest(limit: Self.displayLimit).items
            let views = self.makeViews(next)
            DispatchQueue.main.async { self.showRows(next, views) }
        }
    }

    /// Runs a store change off the main thread, then refreshes the visible list.
    private func mutate(_ body: @escaping (inout ClipHistory) -> Void) {
        ioQueue.async { [weak self] in
            guard let self = self else { return }
            let next = self.store.mutate(body).digest(limit: Self.displayLimit).items
            let views = self.makeViews(next)
            DispatchQueue.main.async { self.showRows(next, views) }
        }
    }

    /// Builds the row text. Runs on the background queue only, never on the main thread.
    private func makeViews(_ entries: [ClipDigestEntry]) -> [RowView] {
        let now = Date()
        return entries.map { item in
            // Cut to the visible length first, so cleanup never scans the whole clip.
            let title = String(item.text.prefix(Self.previewLength))
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\n", with: " ")
            let kind = item.isURL ? "Link" : "Text"
            let when = relativeFormatter.localizedString(for: item.createdAt, relativeTo: now)
            return RowView(title: title, subtitle: "\(kind) · \(when)", pinned: item.pinned)
        }
    }

    /// Pinned items sort first upstream, so the display cap never hides a pin.
    private func showRows(_ next: [ClipDigestEntry], _ nextViews: [RowView]) {
        guard next != rows else { return }            // nothing changed: don't disturb the scroll
        rows = next
        views = nextViews
        if tableView.isDragging || tableView.isDecelerating {
            pendingReload = true                      // apply once scrolling stops
        } else {
            applyRows()
        }
    }

    private func applyRows() {
        pendingReload = false
        tableView.reloadData()
        tableView.backgroundView = rows.isEmpty ? emptyLabel : nil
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
        tableView.rowHeight = 54
        tableView.estimatedRowHeight = 54
        tableView.backgroundView = emptyLabel
        tableView.separatorInset = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)

        styleKey(globeButton, symbol: "globe", label: "Next keyboard")
        globeButton.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)

        styleKey(spaceButton, symbol: nil, label: "Space")
        spaceButton.setTitle("space", for: .normal)
        spaceButton.addTarget(self, action: #selector(insertSpace), for: .touchUpInside)

        styleKey(deleteButton, symbol: "delete.left", label: "Delete")
        deleteButton.addTarget(self, action: #selector(startDeleting), for: .touchDown)
        deleteButton.addTarget(self, action: #selector(stopDeleting),
                               for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])

        styleKey(returnButton, symbol: "return", label: "Return")
        returnButton.addTarget(self, action: #selector(insertReturn), for: .touchUpInside)

        let keyRow = UIStackView(arrangedSubviews: [globeButton, spaceButton, deleteButton, returnButton])
        keyRow.axis = .horizontal
        keyRow.spacing = 6

        memoryLabel.font = .monospacedDigitSystemFont(ofSize: 10, weight: .regular)
        memoryLabel.textColor = .secondaryLabel
        memoryLabel.textAlignment = .right
        let column = UIStackView(arrangedSubviews: [bannerLabel, memoryLabel, tableView, keyRow])
        column.axis = .vertical
        column.spacing = 6
        column.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(column)

        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: view.topAnchor, constant: 6),
            column.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 6),
            column.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -6),
            column.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -6),
            keyRow.heightAnchor.constraint(equalToConstant: 44),
            globeButton.widthAnchor.constraint(equalToConstant: 48),
            deleteButton.widthAnchor.constraint(equalToConstant: 48),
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

    @objc private func insertSpace() {
        textDocumentProxy.insertText(" ")
    }

    @objc private func insertReturn() {
        textDocumentProxy.insertText("\n")
    }

    @objc private func startDeleting() {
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

// MARK: - Clip list

extension KeyboardViewController: UITableViewDataSource, UITableViewDelegate {

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        rows.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: Self.cellID, for: indexPath)
        let view = views[indexPath.row]

        var content = cell.defaultContentConfiguration()
        content.text = view.title
        content.textProperties.numberOfLines = 1
        content.textProperties.font = .preferredFont(forTextStyle: .callout)
        content.secondaryText = view.subtitle
        content.secondaryTextProperties.color = .secondaryLabel
        if view.pinned {
            content.image = UIImage(systemName: "pin.fill")
            content.imageProperties.tintColor = .systemOrange
        }
        cell.contentConfiguration = content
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
        guard indexPath.row < rows.count else { return }
        let entry = rows[indexPath.row]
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
        guard indexPath.row < rows.count else { return nil }
        let item = rows[indexPath.row]

        let delete = UIContextualAction(style: .destructive, title: "Delete") { [weak self] _, _, done in
            guard let self = self else { return done(false) }
            self.mutate { $0.remove(id: item.id) }
            done(true)
        }
        let pin = UIContextualAction(style: .normal, title: item.pinned ? "Unpin" : "Pin") { [weak self] _, _, done in
            guard let self = self else { return done(false) }
            self.mutate { $0.togglePin(id: item.id) }
            done(true)
        }
        pin.backgroundColor = .systemOrange
        return UISwipeActionsConfiguration(actions: [delete, pin])
    }
}
