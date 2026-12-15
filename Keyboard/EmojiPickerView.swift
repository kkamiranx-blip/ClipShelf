// Custom KB. Author: Kamal Ahmed.
import UIKit

/// A grid for choosing the fixed emoji of the keyboard's emoji bar.
/// Tap an emoji to pin it; tap it again, or tap it under Your Emoji, to unpin it.
final class EmojiPickerView: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {

    /// Called when the user is finished, so the keyboard can show the keys again.
    var onDone: (() -> Void)?
    /// Set to make this an emoji keyboard: a tap types the emoji instead of pinning it.
    var onType: ((String) -> Void)?
    var onDelete: (() -> Void)?
    private let typing: Bool

    private static let catalog: [(title: String, emoji: String)] = [
        ("Smileys", "😀😃😄😁😆😅🤣😂🙂🙃😉😊😇🥰😍🤩😘😗😚😙🥲😋😛😜🤪😝🤑🤗🤭🤫🤔🤐🤨😐😑😶😏😒🙄😬🤥😌😔😪🤤😴😷🤒🤕🤢🤮🥵🥶🥴😵🤯🤠🥳🥸😎🤓🧐😕😟🙁☹️😮😯😲😳🥺😦😧😨😰😥😢😭😱😖😣😞😓😩😫🥱😤😡😠🤬😈👿💀☠️💩🤡👻👽🤖"),
        ("Hands and People", "👍👎👌🤌🤏✌️🤞🤟🤘🤙👈👉👆👇☝️✋🤚🖐️🖖👋🤝🙏👏🙌👐🤲💪🦾✍️🤳💅👀👁️🧠🫶🫡🤷🤦🙋🙅🙆💁"),
        ("Hearts and Symbols", "❤️🧡💛💚💙💜🖤🤍🤎💔❣️💕💞💓💗💖💘💝💯💢💥💫💦💨🔥✨⭐🌟⚡☀️🌙🌈☁️❄️💧✅❌❓❗⚠️🚫💤🎵🎶➕➖✔️☑️🔴🟢🔵🟡⚫⚪"),
        ("Animals and Nature", "🐶🐱🐭🐹🐰🦊🐻🐼🐨🐯🦁🐮🐷🐸🐵🙈🙉🙊🐔🐧🐦🦅🦉🦄🐝🦋🐢🐍🐙🐬🐳🦈🌹🌸🌺🌻🌷🌱🌴🌵🍀🍁"),
        ("Food and Drink", "🍎🍊🍋🍌🍉🍇🍓🍒🍑🥭🍍🥥🥑🍅🌶️🌽🥕🍞🧀🍳🥓🍔🍟🍕🌭🌮🌯🥗🍝🍜🍣🍱🍩🍪🎂🍰🍫🍬🍿☕🍵🥤🍺🍻🥂🍷"),
        ("Activities and Objects", "⚽🏀🏈⚾🎾🏐🎱🏓🥊🏆🥇🎯🎮🎲🎸🎹🎤🎧🎬🎨🚗🚕🚌🏎️🚓🚑🚒✈️🚀🚁⛵🚲🏠🏢🏥🏖️🗺️⌚📱💻⌨️🖥️🖨️📷🔋🔌💡🔦📚📖✏️📝📌📎✂️🔒🔑🔨🛠️⚙️🧲💰💵💳📈📉📅⏰⌛📦🎁🎉🎊🎈🏁🚩"),
    ]

    private final class Cell: UICollectionViewCell {
        let label = UILabel()

        override init(frame: CGRect) {
            super.init(frame: frame)
            label.font = .systemFont(ofSize: 28)
            label.textAlignment = .center
            label.frame = contentView.bounds
            label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            contentView.addSubview(label)
            contentView.layer.cornerRadius = 10
            contentView.layer.cornerCurve = .continuous
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) is not used")
        }
    }

    private final class Header: UICollectionReusableView {
        let label = UILabel()

        override init(frame: CGRect) {
            super.init(frame: frame)
            label.font = .systemFont(ofSize: 13, weight: .semibold)
            label.textColor = .secondaryLabel
            label.frame = bounds.insetBy(dx: 14, dy: 0)
            label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(label)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) is not used")
        }
    }

    private let directory: URL
    private var pins: [String]
    private let sections: [(title: String, emoji: [String])]
    private let collection: UICollectionView
    private let titleLabel = UILabel()
    private let tick = UISelectionFeedbackGenerator()
    var hapticsOn = true

    init(directory: URL, headerHeight: CGFloat, typing: Bool = false) {
        self.typing = typing
        self.directory = directory
        pins = EmojiPins.load(from: directory)
        sections = Self.catalog.map { ($0.title, EmojiPins.parse($0.emoji, limit: .max)) }
        let layout = UICollectionViewFlowLayout()
        layout.itemSize = CGSize(width: 42, height: 42)
        layout.minimumInteritemSpacing = 1
        layout.minimumLineSpacing = 2
        layout.sectionInset = UIEdgeInsets(top: 0, left: 10, bottom: 8, right: 10)
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: .zero)

        var done = UIButton.Configuration.plain()
        if #available(iOS 26.0, *) { done = .glass() } else { done = .gray() }
        done.title = typing ? "ABC" : "Done"
        done.cornerStyle = .capsule
        done.baseForegroundColor = .label
        done.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 14, bottom: 0, trailing: 14)
        let doneButton = UIButton(configuration: done)
        doneButton.addTarget(self, action: #selector(doneTapped), for: .touchUpInside)

        var clear = UIButton.Configuration.plain()
        if typing {
            clear.image = UIImage(systemName: "delete.left")
            clear.baseForegroundColor = .label
        } else {
            clear.title = "Clear"
            clear.baseForegroundColor = .secondaryLabel
        }
        let clearButton = UIButton(configuration: clear)
        clearButton.addTarget(self, action: #selector(clearTapped), for: .touchUpInside)

        titleLabel.font = .systemFont(ofSize: 16, weight: .semibold)
        titleLabel.textAlignment = .center
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.8

        collection.backgroundColor = .clear
        collection.dataSource = self
        collection.delegate = self
        collection.register(Cell.self, forCellWithReuseIdentifier: "emoji")
        collection.register(Header.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader,
                            withReuseIdentifier: "header")

        for item in [clearButton, titleLabel, doneButton, collection] as [UIView] {
            item.translatesAutoresizingMaskIntoConstraints = false
            addSubview(item)
        }
        doneButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        clearButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            clearButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            clearButton.centerYAnchor.constraint(equalTo: topAnchor, constant: headerHeight / 2),
            doneButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            doneButton.centerYAnchor.constraint(equalTo: clearButton.centerYAnchor),
            doneButton.heightAnchor.constraint(equalToConstant: 34),
            titleLabel.centerYAnchor.constraint(equalTo: clearButton.centerYAnchor),
            titleLabel.leadingAnchor.constraint(equalTo: clearButton.trailingAnchor, constant: 4),
            titleLabel.trailingAnchor.constraint(equalTo: doneButton.leadingAnchor, constant: -4),
            collection.topAnchor.constraint(equalTo: topAnchor, constant: headerHeight),
            collection.leadingAnchor.constraint(equalTo: leadingAnchor),
            collection.trailingAnchor.constraint(equalTo: trailingAnchor),
            collection.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        updateTitle()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// Picks up pins changed elsewhere, such as in the app or the emoji bar.
    func refresh() {
        pins = EmojiPins.load(from: directory)
        updateTitle()
        collection.reloadData()
        collection.contentOffset = .zero
    }

    private func updateTitle() {
        if typing {
            titleLabel.text = "Emoji"
        } else {
            titleLabel.text = pins.isEmpty ? "Tap emoji to pin them" : "\(pins.count) pinned"
        }
    }

    private func commit() {
        EmojiPins.save(pins, to: directory)
        updateTitle()
        collection.reloadData()
        if hapticsOn { tick.selectionChanged() }
    }

    @objc private func doneTapped() {
        onDone?()
    }

    @objc private func clearTapped() {
        if typing { return onDelete?() ?? () }
        guard !pins.isEmpty else { return }
        pins = []
        commit()
    }

    // MARK: Collection view

    private func emoji(at indexPath: IndexPath) -> String {
        indexPath.section == 0 ? pins[indexPath.item] : sections[indexPath.section - 1].emoji[indexPath.item]
    }

    func numberOfSections(in collectionView: UICollectionView) -> Int {
        sections.count + 1
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        section == 0 ? pins.count : sections[section - 1].emoji.count
    }

    func collectionView(_ collectionView: UICollectionView,
                        cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "emoji", for: indexPath)
        guard let emojiCell = cell as? Cell else { return cell }
        let value = emoji(at: indexPath)
        emojiCell.label.text = value
        // In the catalogue, pinned emoji are marked so it is clear what is already chosen.
        let marked = !typing && indexPath.section > 0 && pins.contains(value)
        emojiCell.contentView.backgroundColor = marked ? UIColor.label.withAlphaComponent(0.2) : .clear
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String,
                        at indexPath: IndexPath) -> UICollectionReusableView {
        let view = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: "header",
                                                                   for: indexPath)
        if let header = view as? Header {
            if indexPath.section == 0 {
                if typing {
                    header.label.text = pins.isEmpty ? "" : "Your Emoji"
                } else {
                    header.label.text = pins.isEmpty ? "Your Emoji: none yet" : "Your Emoji (tap to remove)"
                }
            } else {
                header.label.text = sections[indexPath.section - 1].title
            }
        }
        return view
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
                        referenceSizeForHeaderInSection section: Int) -> CGSize {
        CGSize(width: collectionView.bounds.width, height: 26)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        let value = emoji(at: indexPath)
        if typing {
            onType?(value)
            if hapticsOn { tick.selectionChanged() }
            return
        }
        if let index = pins.firstIndex(of: value) {
            pins.remove(at: index)
        } else if pins.count < EmojiPins.limit {
            pins.append(value)
        } else {
            return
        }
        commit()
    }
}
