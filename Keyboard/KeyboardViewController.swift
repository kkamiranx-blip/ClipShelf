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

    private let location = SharedContainer.resolve()
    private lazy var store = ClipStore(directory: location.directory)
    private var rows: [ClipItem] = []

    private var pollTimer: Timer?
    private var deleteDelayTimer: Timer?
    private var deleteRepeatTimer: Timer?
    private var lastPolledChangeCount: Int?
    private var heightConstraint: NSLayoutConstraint?

    private let bannerLabel = UILabel()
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
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if heightConstraint == nil {
            let constraint = view.heightAnchor.constraint(equalToConstant: Self.panelHeight)
            constraint.priority = UILayoutPriority(999)
            constraint.isActive = true
            heightConstraint = constraint
        }
        bannerLabel.isHidden = hasFullAccess
        show(store.load())
        lastPolledChangeCount = nil
        captureIfNeeded()
        startPolling()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        pollTimer?.invalidate()
        pollTimer = nil
        stopDeleting()
    }

    override func viewWillLayoutSubviews() {
        globeButton.isHidden = !needsInputModeSwitchKey
        // iPhone in landscape has a compact height; a 290 pt panel would cover the text field.
        heightConstraint?.constant = traitCollection.verticalSizeClass == .compact
            ? Self.compactPanelHeight : Self.panelHeight
        super.viewWillLayoutSubviews()
    }

    // MARK: Clipboard capture

    private func startPolling() {
        pollTimer?.invalidate()
        // Scheduled on the main run loop, so the block always runs on the main thread.
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self = self else { return }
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

        let saved = store.load()
        guard saved.needsCapture(changeCount: changeCount) else {
            show(saved)
            return
        }
        var text: String?
        if pasteboard.hasStrings {
            text = pasteboard.string
        } else if pasteboard.hasURLs {
            text = pasteboard.url?.absoluteString
        }
        show(store.mutate { $0.capture(text: text, changeCount: changeCount) })
    }

    private func show(_ history: ClipHistory) {
        rows = history.ordered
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
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 52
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

        let column = UIStackView(arrangedSubviews: [bannerLabel, tableView, keyRow])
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
        let item = rows[indexPath.row]

        var content = cell.defaultContentConfiguration()
        let flattened = item.text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: " ")
        content.text = String(flattened.prefix(Self.previewLength))
        content.textProperties.numberOfLines = 2
        content.textProperties.font = .preferredFont(forTextStyle: .callout)
        content.secondaryText = relativeFormatter.localizedString(for: item.createdAt, relativeTo: Date())
        content.secondaryTextProperties.color = .secondaryLabel
        if item.pinned {
            content.image = UIImage(systemName: "pin.fill")
            content.imageProperties.tintColor = .systemOrange
        }
        cell.contentConfiguration = content
        cell.backgroundColor = .clear
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.row < rows.count else { return }
        textDocumentProxy.insertText(rows[indexPath.row].text)
    }

    func tableView(_ tableView: UITableView,
                   trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard indexPath.row < rows.count else { return nil }
        let item = rows[indexPath.row]

        let delete = UIContextualAction(style: .destructive, title: "Delete") { [weak self] _, _, done in
            guard let self = self else { return done(false) }
            self.show(self.store.mutate { $0.remove(id: item.id) })
            done(true)
        }
        let pin = UIContextualAction(style: .normal, title: item.pinned ? "Unpin" : "Pin") { [weak self] _, _, done in
            guard let self = self else { return done(false) }
            self.show(self.store.mutate { $0.togglePin(id: item.id) })
            done(true)
        }
        pin.backgroundColor = .systemOrange
        return UISwipeActionsConfiguration(actions: [delete, pin])
    }
}
