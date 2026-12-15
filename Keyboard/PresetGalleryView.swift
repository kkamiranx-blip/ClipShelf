// Custom KB. Author: Kamal Ahmed.
import UIKit

/// A grid of keyboard pictures, one for each preset, shown in place of the keys.
/// Tap a picture to use that preset.
final class PresetGalleryView: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {

    var onPick: ((KeyboardPreset) -> Void)?
    var onDone: (() -> Void)?
    /// The user's current look. Pictures are drawn on top of its sizes.
    var base = KeyboardStyle() {
        didSet {
            guard oldValue != base else { return }
            PresetPhoto.reset()
            collection.reloadData()
        }
    }

    private final class Cell: UICollectionViewCell {
        let image = UIImageView()
        let label = UILabel()

        override init(frame: CGRect) {
            super.init(frame: frame)
            image.contentMode = .scaleAspectFit
            label.font = .systemFont(ofSize: 12, weight: .medium)
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.8
            contentView.addSubview(image)
            contentView.addSubview(label)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) is not used")
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            image.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height - 18)
            label.frame = CGRect(x: 0, y: bounds.height - 17, width: bounds.width, height: 16)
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

    private let sections: [(title: String, presets: [KeyboardPreset])]
    private let collection: UICollectionView

    init(headerHeight: CGFloat) {
        sections = KeyboardPreset.categories.map { category in
            (category, KeyboardPreset.all.filter { $0.category == category })
        }
        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 10
        layout.minimumLineSpacing = 10
        layout.sectionInset = UIEdgeInsets(top: 0, left: 10, bottom: 10, right: 10)
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: .zero)

        var done = UIButton.Configuration.plain()
        if #available(iOS 26.0, *) { done = .glass() } else { done = .gray() }
        done.title = "Done"
        done.cornerStyle = .capsule
        done.baseForegroundColor = .label
        done.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 14, bottom: 0, trailing: 14)
        let doneButton = UIButton(configuration: done)
        doneButton.addTarget(self, action: #selector(doneTapped), for: .touchUpInside)

        let title = UILabel()
        title.text = "\(KeyboardPreset.all.count) Presets"
        title.font = .systemFont(ofSize: 16, weight: .semibold)

        collection.backgroundColor = .clear
        collection.dataSource = self
        collection.delegate = self
        collection.register(Cell.self, forCellWithReuseIdentifier: "preset")
        collection.register(Header.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader,
                            withReuseIdentifier: "header")

        for item in [title, doneButton, collection] as [UIView] {
            item.translatesAutoresizingMaskIntoConstraints = false
            addSubview(item)
        }
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            title.centerYAnchor.constraint(equalTo: topAnchor, constant: headerHeight / 2),
            doneButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            doneButton.centerYAnchor.constraint(equalTo: title.centerYAnchor),
            doneButton.heightAnchor.constraint(equalToConstant: 34),
            collection.topAnchor.constraint(equalTo: topAnchor, constant: headerHeight),
            collection.leadingAnchor.constraint(equalTo: leadingAnchor),
            collection.trailingAnchor.constraint(equalTo: trailingAnchor),
            collection.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    @objc private func doneTapped() {
        onDone?()
    }

    private var cellWidth: CGFloat {
        max(120, ((collection.bounds.width - 30) / 2).rounded(.down))
    }

    // MARK: Collection view

    func numberOfSections(in collectionView: UICollectionView) -> Int {
        sections.count
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        sections[section].presets.count
    }

    func collectionView(_ collectionView: UICollectionView,
                        cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "preset", for: indexPath)
        guard let presetCell = cell as? Cell else { return cell }
        let preset = sections[indexPath.section].presets[indexPath.item]
        presetCell.image.image = PresetPhoto.image(for: preset, base: base, width: cellWidth)
        presetCell.label.text = preset.name
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        // Pictures keep the keyboard's own shape; the name sits underneath.
        let keys = CGFloat(base[.keyHeight] + base[.rowGap]) * (4 + TypingView.numberRowWeight) + 12
        return CGSize(width: cellWidth, height: (cellWidth * keys / 440).rounded() + 18)
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String,
                        at indexPath: IndexPath) -> UICollectionReusableView {
        let view = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: "header",
                                                                   for: indexPath)
        (view as? Header)?.label.text = sections[indexPath.section].title
        return view
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
                        referenceSizeForHeaderInSection section: Int) -> CGSize {
        CGSize(width: collectionView.bounds.width, height: 26)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        onPick?(sections[indexPath.section].presets[indexPath.item])
    }
}
