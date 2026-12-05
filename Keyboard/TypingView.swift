import UIKit

@MainActor
protocol TypingViewDelegate: AnyObject {
    func typingInsert(_ text: String)
    func typingDeleteBegan()
    func typingDeleteEnded()
    func typingReturn()
    func typingShowClips()
}

/// The typing keys: a number row, three letter or symbol rows, and a bottom row
/// with the clips key where the stock keyboard keeps dictation.
///
/// One view handles every touch itself instead of using a button per key. That
/// keeps memory low and lets a touch that lands between keys go to the nearest one.
final class TypingView: UIView {

    enum Action: Equatable {
        case char(String), shift, delete, symbols, altSymbols, letters, space, clips, enter
    }

    private enum Page { case letters, symbols, altSymbols }

    private final class Key {
        let action: Action
        /// Width in tenths of the keyboard width.
        let units: CGFloat
        let view = UIView()
        let label = UILabel()
        let icon = UIImageView()
        /// The full touch area, including the gaps around the drawn key.
        var cell = CGRect.zero

        init(_ action: Action, units: CGFloat = 1) {
            self.action = action
            self.units = units
        }

        var isSpecial: Bool {
            switch action {
            case .char, .space: return false
            default: return true
            }
        }
    }

    weak var delegate: TypingViewDelegate?

    /// A real button, because iOS's keyboard switcher needs the touch events of a control.
    let globeButton = UIButton(type: .system)
    var showsGlobe = false {
        didSet { if oldValue != showsGlobe { rebuild() } }
    }

    private var page = Page.letters
    private var shifted = false
    private var capsLock = false
    private var lastShiftTap: TimeInterval = 0
    private var rows: [[Key]] = []
    private var active: [UITouch: Key] = [:]

    private static let globeUnits: CGFloat = 1.25

    private static let letterColor = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.30) : .white
    }
    private static let specialColor = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.12)
            : UIColor(red: 0.67, green: 0.70, blue: 0.74, alpha: 1)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
        globeButton.setImage(UIImage(systemName: "globe"), for: .normal)
        globeButton.tintColor = .label
        globeButton.backgroundColor = Self.specialColor
        globeButton.layer.cornerRadius = 5
        globeButton.accessibilityLabel = "Next keyboard"
        globeButton.isHidden = true
        addSubview(globeButton)
        rebuild()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    // MARK: Shift

    /// Called by the controller at sentence starts. Caps lock always wins.
    func setAutoShift(_ on: Bool) {
        guard !capsLock, shifted != on else { return }
        shifted = on
        refreshLabels()
    }

    private func tapShift() {
        let now = CACurrentMediaTime()
        if capsLock {
            capsLock = false
            shifted = false
        } else if shifted && now - lastShiftTap < 0.35 {
            capsLock = true
        } else {
            shifted.toggle()
        }
        lastShiftTap = now
        refreshLabels()
    }

    // MARK: Building keys

    private func makeRows() -> [[Key]] {
        func chars(_ text: String, units: CGFloat = 1) -> [Key] {
            text.map { Key(.char(String($0)), units: units) }
        }
        let punctuation = chars(".,?!'", units: 1.4)
        let middle: [[Key]]
        switch page {
        case .letters:
            middle = [
                chars("qwertyuiop"),
                chars("asdfghjkl"),
                [Key(.shift, units: 1.5)] + chars("zxcvbnm") + [Key(.delete, units: 1.5)],
            ]
        case .symbols:
            middle = [
                chars("-/:;()$&@\""),
                chars("[]{}#%^*+="),
                [Key(.altSymbols, units: 1.5)] + punctuation + [Key(.delete, units: 1.5)],
            ]
        case .altSymbols:
            middle = [
                chars("_\\|~<>€£¥•"),
                chars("`°§¡¿«»…·✓"),
                [Key(.symbols, units: 1.5)] + punctuation + [Key(.delete, units: 1.5)],
            ]
        }
        let bottom = [
            Key(page == .letters ? .symbols : .letters, units: showsGlobe ? 1.25 : 1.5),
            Key(.space, units: showsGlobe ? 4 : 5),
            Key(.clips, units: 1.25),
            Key(.enter, units: 2.25),
        ]
        return [chars("1234567890")] + middle + [bottom]
    }

    private func rebuild() {
        // Keys are about to be replaced, so let go of any finger still holding one.
        for (touch, key) in Array(active) { finish(touch, key: key, fire: false) }
        for row in rows { for key in row { key.view.removeFromSuperview() } }
        rows = makeRows()
        for row in rows {
            for key in row {
                key.view.isUserInteractionEnabled = false
                key.view.layer.cornerRadius = 5
                key.view.backgroundColor = key.isSpecial ? Self.specialColor : Self.letterColor
                key.label.textAlignment = .center
                key.label.textColor = .label
                key.label.adjustsFontSizeToFitWidth = true
                key.label.minimumScaleFactor = 0.6
                key.icon.contentMode = .center
                key.icon.tintColor = .label
                key.view.addSubview(key.label)
                key.view.addSubview(key.icon)
                addSubview(key.view)
            }
        }
        globeButton.isHidden = !showsGlobe
        refreshLabels()
        setNeedsLayout()
    }

    private func refreshLabels() {
        let upper = page == .letters && shifted
        for row in rows {
            for key in row {
                var text: String?
                var symbol: String?
                var size: CGFloat = 16
                switch key.action {
                case .char(let value):
                    text = upper ? value.uppercased() : value
                    size = 22
                case .space: text = "space"
                case .symbols: text = "123"
                case .altSymbols: text = "#+="
                case .letters: text = "ABC"
                case .shift: symbol = capsLock ? "capslock.fill" : (shifted ? "shift.fill" : "shift")
                case .delete: symbol = "delete.left"
                case .clips: symbol = "doc.on.clipboard"
                case .enter: symbol = "return"
                }
                key.label.text = text
                key.label.font = .systemFont(ofSize: size)
                key.icon.image = symbol.flatMap { UIImage(systemName: $0) }
                switch key.action {
                case .clips: key.view.accessibilityLabel = "Clips"
                case .enter: key.view.accessibilityLabel = "Return"
                case .delete: key.view.accessibilityLabel = "Delete"
                case .shift: key.view.accessibilityLabel = "Shift"
                default: break
                }
            }
        }
    }

    // MARK: Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !rows.isEmpty, bounds.width > 0 else { return }
        let rowHeight = bounds.height / CGFloat(rows.count)
        let unit = bounds.width / 10
        let gapY = min(5, rowHeight * 0.11)
        for (r, row) in rows.enumerated() {
            let isBottom = r == rows.count - 1
            let total = row.reduce(0) { $0 + $1.units } + (isBottom && showsGlobe ? Self.globeUnits : 0)
            var x = (10 - total) / 2 * unit
            let y = CGFloat(r) * rowHeight
            for (i, key) in row.enumerated() {
                let width = key.units * unit
                key.cell = CGRect(x: x, y: y, width: width, height: rowHeight)
                key.view.frame = key.cell.insetBy(dx: 3, dy: gapY)
                key.label.frame = key.view.bounds.insetBy(dx: 2, dy: 0)
                key.icon.frame = key.view.bounds
                x += width
                if isBottom && i == 0 && showsGlobe {
                    let globeWidth = Self.globeUnits * unit
                    globeButton.frame = CGRect(x: x, y: y, width: globeWidth, height: rowHeight)
                        .insetBy(dx: 3, dy: gapY)
                    x += globeWidth
                }
            }
        }
    }

    /// The key for a point: the row under the finger, then the nearest key in it.
    private func key(at point: CGPoint) -> Key? {
        guard !rows.isEmpty, bounds.height > 0 else { return nil }
        let rowHeight = bounds.height / CGFloat(rows.count)
        let r = max(0, min(rows.count - 1, Int(point.y / rowHeight)))
        var best: Key?
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for key in rows[r] {
            let distance: CGFloat
            if point.x < key.cell.minX {
                distance = key.cell.minX - point.x
            } else if point.x > key.cell.maxX {
                distance = point.x - key.cell.maxX
            } else {
                distance = 0
            }
            if distance < bestDistance {
                bestDistance = distance
                best = key
            }
        }
        return best
    }

    private func setHighlighted(_ key: Key, _ on: Bool) {
        let normal = key.isSpecial ? Self.specialColor : Self.letterColor
        let pressed = key.isSpecial ? Self.letterColor : Self.specialColor
        key.view.backgroundColor = on ? pressed : normal
    }

    // MARK: Touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            // A second finger commits the key the first is still holding, so fast typing never drops a letter.
            for (other, held) in Array(active) where other !== touch {
                finish(other, key: held, fire: true)
            }
            guard let key = key(at: touch.location(in: self)) else { continue }
            active[touch] = key
            setHighlighted(key, true)
            switch key.action {
            case .delete: delegate?.typingDeleteBegan()
            case .shift: tapShift()
            default: break
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let old = active[touch] else { continue }
            if old.action == .delete || old.action == .shift { continue }
            guard let new = key(at: touch.location(in: self)), new !== old else { continue }
            if new.action == .delete || new.action == .shift { continue }
            setHighlighted(old, false)
            setHighlighted(new, true)
            active[touch] = new
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let key = active[touch] else { continue }
            finish(touch, key: key, fire: true)
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let key = active[touch] else { continue }
            finish(touch, key: key, fire: false)
        }
    }

    private func finish(_ touch: UITouch, key: Key, fire: Bool) {
        active[touch] = nil
        setHighlighted(key, false)
        switch key.action {
        case .delete: delegate?.typingDeleteEnded()
        case .shift: break
        default: if fire { perform(key.action) }
        }
    }

    private func perform(_ action: Action) {
        switch action {
        case .char(let value):
            let out = page == .letters && shifted ? value.uppercased() : value
            // Drop one-shot shift first: the delegate may turn it back on for a new sentence.
            if shifted && !capsLock {
                shifted = false
                refreshLabels()
            }
            delegate?.typingInsert(out)
        case .space:
            if page != .letters {
                page = .letters
                rebuild()
            }
            delegate?.typingInsert(" ")
        case .enter: delegate?.typingReturn()
        case .clips: delegate?.typingShowClips()
        case .symbols:
            page = .symbols
            rebuild()
        case .altSymbols:
            page = .altSymbols
            rebuild()
        case .letters:
            page = .letters
            rebuild()
        case .shift, .delete:
            break
        }
    }
}
