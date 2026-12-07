import AudioToolbox
import UIKit

@MainActor
protocol TypingViewDelegate: AnyObject {
    func typingInsert(_ text: String)
    func typingSpace()
    func typingDeleteBegan()
    func typingDeleteEnded()
    func typingReturn()
    /// Space-bar drag: move the cursor by this many characters.
    func typingMoveCursor(by offset: Int)
    func typingCursorMoveEnded()
}

/// The typing keys, laid out and coloured like the iOS 26 system keyboard.
///
/// One view handles every touch itself instead of using a button per key. That
/// keeps memory low and lets a touch that lands between keys go to the nearest one.
final class TypingView: UIView {

    enum Action: Equatable {
        case char(String), shift, delete, symbols, altSymbols, letters, space, enter
    }

    private enum Page { case letters, symbols, altSymbols }

    private final class Key {
        let action: Action
        /// Width in tenths of the usable keyboard width.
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
    var showsNumberRow = true {
        didSet { if oldValue != showsNumberRow { rebuild() } }
    }
    var hapticsOn = true
    var clicksOn = true
    /// The small language tag in the corner of the space bar.
    var languageTag = "EN" {
        didSet { spaceTag.text = languageTag }
    }

    private var page = Page.letters
    private var shifted = false
    private var capsLock = false
    private var lastShiftTap: TimeInterval = 0
    private var rows: [[Key]] = []
    /// The bottom edge of each row's touch band.
    private var rowBottoms: [CGFloat] = []
    private var active: [UITouch: Key] = [:]
    private let spaceTag = UILabel()

    private var returnSymbol = "return"
    private var returnProminent = false
    private let haptic = UIImpactFeedbackGenerator(style: .light)

    // Space-bar cursor drag, as on the system keyboard.
    private var spaceTouch: UITouch?
    private var spaceStartX: CGFloat = 0
    private var trackX: CGFloat = 0
    private var trackRemainder: CGFloat = 0
    private var trackpadOn = false
    private var trackpadTimer: Timer?

    // MARK: Look

    /// Measured from the iOS 26 keyboard: about 5.5 pt between keys and 11 pt between rows.
    private static let gapX: CGFloat = 3.25
    private static let rowGapFraction: CGFloat = 0.22
    private static let sideMargin: CGFloat = 3
    private static let cornerRadius: CGFloat = 7.5
    /// The number row is a little shorter than the letter rows.
    static let numberRowWeight: CGFloat = 0.89

    private static let letterColor = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.19) : .white
    }
    private static let specialColor = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.10)
            : UIColor(red: 0.69, green: 0.71, blue: 0.75, alpha: 0.72)
    }
    private static let pressedLetterColor = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.36)
            : UIColor(red: 0.69, green: 0.71, blue: 0.75, alpha: 1)
    }
    private static let letterFont = UIFont.systemFont(ofSize: 21.5, weight: .regular)
    private static let wordFont = UIFont.systemFont(ofSize: 15, weight: .regular)
    private static let iconConfig = UIImage.SymbolConfiguration(pointSize: 16.5, weight: .regular)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
        var config = UIButton.Configuration.plain()
        config.image = UIImage(systemName: "globe", withConfiguration: Self.iconConfig)
        config.baseForegroundColor = .label
        globeButton.configuration = config
        globeButton.backgroundColor = Self.specialColor
        globeButton.layer.cornerRadius = Self.cornerRadius
        globeButton.layer.cornerCurve = .continuous
        globeButton.accessibilityLabel = "Next keyboard"
        globeButton.isHidden = true
        addSubview(globeButton)

        spaceTag.text = languageTag
        spaceTag.font = .systemFont(ofSize: 10, weight: .medium)
        spaceTag.textColor = .secondaryLabel
        rebuild()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    // MARK: State from the controller

    /// Called by the controller at sentence starts. Caps lock always wins.
    func setAutoShift(_ on: Bool) {
        guard !capsLock, page == .letters, shifted != on else { return }
        shifted = on
        refreshLabels()
    }

    /// Matches the return key to the text field: a blue key for Send, Go, Search and the like.
    func setReturn(symbol: String, prominent: Bool) {
        guard symbol != returnSymbol || prominent != returnProminent else { return }
        returnSymbol = symbol
        returnProminent = prominent
        restyle()
        refreshLabels()
    }

    /// Back to letters, as when the keyboard first opens.
    func resetPage() {
        guard page != .letters else { return }
        page = .letters
        rebuild()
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
        func chars(_ text: String) -> [Key] {
            text.map { Key(.char(String($0))) }
        }
        let digits = chars("1234567890")
        let punctuation = ".,?!'".map { Key(.char(String($0)), units: 1.4) }
        var middle: [[Key]]
        switch page {
        case .letters:
            middle = [
                chars("qwertyuiop"),
                chars("asdfghjkl"),
                [Key(.shift, units: 1.5)] + chars("zxcvbnm") + [Key(.delete, units: 1.5)],
            ]
            if showsNumberRow { middle.insert(digits, at: 0) }
        case .symbols:
            middle = [digits, chars("-/:;()$&@\"")]
            if showsNumberRow { middle.append(chars("[]{}#%^*+=")) }
            middle.append([Key(.altSymbols, units: 1.5)] + punctuation + [Key(.delete, units: 1.5)])
        case .altSymbols:
            middle = [chars("[]{}#%^*+="), chars("_\\|~<>€£¥•")]
            if showsNumberRow { middle.insert(digits, at: 0) }
            middle.append([Key(.symbols, units: 1.5)] + punctuation + [Key(.delete, units: 1.5)])
        }
        let modeKey = Key(page == .letters ? .symbols : .letters, units: showsGlobe ? 1.55 : 2.1)
        let bottom = [modeKey, Key(.space, units: showsGlobe ? 4.7 : 5.4), Key(.enter, units: 2.5)]
        return middle + [bottom]
    }

    private func rebuild() {
        // Keys are about to be replaced, so let go of any finger still holding one.
        for (touch, key) in Array(active) { finish(touch, key: key, fire: false) }
        endTrackpad()
        spaceTag.removeFromSuperview()
        for row in rows { for key in row { key.view.removeFromSuperview() } }
        rows = makeRows()
        for row in rows {
            for key in row {
                key.view.isUserInteractionEnabled = false
                key.view.layer.cornerRadius = Self.cornerRadius
                key.view.layer.cornerCurve = .continuous
                key.view.layer.shadowColor = UIColor.black.cgColor
                key.view.layer.shadowOffset = CGSize(width: 0, height: 1)
                key.view.layer.shadowRadius = 0
                key.label.textAlignment = .center
                key.label.textColor = .label
                if case .char = key.action {
                    key.label.font = Self.letterFont
                } else {
                    key.label.font = Self.wordFont
                }
                key.icon.contentMode = .center
                key.icon.preferredSymbolConfiguration = Self.iconConfig
                key.view.addSubview(key.label)
                key.view.addSubview(key.icon)
                if key.action == .space { key.view.addSubview(spaceTag) }
                addSubview(key.view)
            }
        }
        globeButton.isHidden = !showsGlobe
        restyle()
        refreshLabels()
        setNeedsLayout()
    }

    /// Colours only. Runs when keys are built and when light or dark mode changes.
    private func restyle() {
        let dark = traitCollection.userInterfaceStyle == .dark
        for row in rows {
            for key in row {
                key.view.backgroundColor = normalColor(key)
                // Light keys sit on a hairline shadow, as on the system keyboard.
                key.view.layer.shadowOpacity = dark ? 0 : 0.18
                key.icon.tintColor = key.action == .enter && returnProminent ? .white : .label
            }
        }
        globeButton.backgroundColor = Self.specialColor
    }

    private func normalColor(_ key: Key) -> UIColor {
        if key.action == .enter && returnProminent { return .systemBlue }
        return key.isSpecial ? Self.specialColor : Self.letterColor
    }

    /// Text and icons only, so a shift change costs almost nothing.
    private func refreshLabels() {
        let upper = page == .letters && shifted
        for row in rows {
            for key in row {
                switch key.action {
                case .char(let value): key.label.text = upper ? value.uppercased() : value
                case .space: key.label.text = nil
                case .symbols: key.label.text = "123"
                case .altSymbols: key.label.text = "#+="
                case .letters: key.label.text = "ABC"
                case .shift:
                    let name = capsLock ? "capslock.fill" : (shifted ? "shift.fill" : "shift")
                    key.icon.image = UIImage(systemName: name)
                case .delete: key.icon.image = UIImage(systemName: "delete.left")
                case .enter: key.icon.image = UIImage(systemName: returnSymbol)
                }
            }
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        restyle()
    }

    // MARK: Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !rows.isEmpty, bounds.width > 0, bounds.height > 0 else { return }
        // Five rows means the top one is digits, which is drawn a little shorter.
        let weights: [CGFloat] = rows.indices.map { $0 == 0 && rows.count == 5 ? Self.numberRowWeight : 1 }
        let unitHeight = bounds.height / weights.reduce(0, +)
        let unit = (bounds.width - Self.sideMargin * 2) / 10
        let trim = unit * 0.2
        rowBottoms = []
        var y: CGFloat = 0
        for (r, row) in rows.enumerated() {
            let rowHeight = unitHeight * weights[r]
            rowBottoms.append(y + rowHeight)
            let insetY = rowHeight * Self.rowGapFraction / 2
            let isBottom = r == rows.count - 1
            let globeUnits: CGFloat = isBottom && showsGlobe ? 1.25 : 0
            let total = row.reduce(0) { $0 + $1.units } + globeUnits
            var x = Self.sideMargin + (10 - total) / 2 * unit
            for (i, key) in row.enumerated() {
                let width = key.units * unit
                key.cell = CGRect(x: x, y: y, width: width, height: rowHeight)
                var frame = key.cell.insetBy(dx: Self.gapX, dy: insetY)
                // Shift and delete are drawn narrower than their touch area, leaving a gap to the letters.
                if !isBottom {
                    switch key.action {
                    case .shift, .altSymbols, .symbols:
                        frame.size.width -= trim
                    case .delete:
                        frame.origin.x += trim
                        frame.size.width -= trim
                    default:
                        break
                    }
                }
                key.view.frame = frame
                key.view.layer.shadowPath = UIBezierPath(
                    roundedRect: key.view.bounds, cornerRadius: Self.cornerRadius).cgPath
                key.label.frame = key.view.bounds
                key.icon.frame = key.view.bounds
                if key.action == .space {
                    spaceTag.sizeToFit()
                    spaceTag.frame.origin = CGPoint(
                        x: frame.width - spaceTag.frame.width - 7,
                        y: frame.height - spaceTag.frame.height - 3)
                }
                x += width
                if isBottom && i == 0 && showsGlobe {
                    let globeWidth = globeUnits * unit
                    globeButton.frame = CGRect(x: x, y: y, width: globeWidth, height: rowHeight)
                        .insetBy(dx: Self.gapX, dy: insetY)
                    x += globeWidth
                }
            }
            y += rowHeight
        }
    }

    /// The key for a point: the row under the finger, then the nearest key in it.
    private func key(at point: CGPoint) -> Key? {
        guard !rows.isEmpty, rowBottoms.count == rows.count else { return nil }
        let r = rowBottoms.firstIndex { point.y < $0 } ?? rows.count - 1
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
        guard on else {
            key.view.backgroundColor = normalColor(key)
            return
        }
        key.view.backgroundColor = key.isSpecial ? Self.letterColor : Self.pressedLetterColor
    }

    // MARK: Feedback

    private func feedback(for key: Key) {
        if hapticsOn { haptic.impactOccurred(intensity: 0.6) }
        guard clicksOn else { return }
        // The system keyboard's own click sounds. They follow the silent switch.
        switch key.action {
        case .char, .space: AudioServicesPlaySystemSound(1104)
        case .delete: AudioServicesPlaySystemSound(1155)
        default: AudioServicesPlaySystemSound(1156)
        }
    }

    // MARK: Touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            // Space types when the thumb lifts. If the next key lands first, type the
            // space now so fast typing never swaps or drops it.
            if let held = spaceTouch, !trackpadOn, held !== touch, let spaceKey = active[held] {
                spaceTouch = nil
                trackpadTimer?.invalidate()
                trackpadTimer = nil
                active[held] = nil
                setHighlighted(spaceKey, false)
                perform(.space)
            }
            guard !trackpadOn, let key = key(at: touch.location(in: self)) else { continue }
            active[touch] = key
            setHighlighted(key, true)
            feedback(for: key)
            switch key.action {
            case .delete:
                delegate?.typingDeleteBegan()
            case .shift:
                tapShift()
            case .space:
                spaceTouch = touch
                spaceStartX = touch.location(in: self).x
                trackpadTimer?.invalidate()
                trackpadTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self = self, let held = self.spaceTouch else { return }
                        self.beginTrackpad(at: held.location(in: self).x)
                    }
                }
            case .enter:
                break   // fires when the finger lifts, so a brush past it does nothing
            default:
                // Letters go in the moment the finger lands, so a press is never lost or late.
                perform(key.action)
            }
        }
        haptic.prepare()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let space = spaceTouch, touches.contains(space) else { return }
        let x = space.location(in: self).x
        // The cursor drag starts only after a hold. A thumb that slides during a quick
        // tap must still type a space.
        guard trackpadOn else { return }
        trackRemainder += x - trackX
        trackX = x
        let step: CGFloat = 9
        let moves = Int(trackRemainder / step)
        if moves != 0 {
            trackRemainder -= CGFloat(moves) * step
            delegate?.typingMoveCursor(by: moves)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let key = active[touch] else { continue }
            let inside = key.cell.insetBy(dx: -22, dy: -22).contains(touch.location(in: self))
            finish(touch, key: key, fire: inside)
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
        case .delete:
            delegate?.typingDeleteEnded()
        case .enter:
            if fire { delegate?.typingReturn() }
        case .space:
            guard touch === spaceTouch else { break }
            spaceTouch = nil
            trackpadTimer?.invalidate()
            trackpadTimer = nil
            if trackpadOn {
                endTrackpad()
                delegate?.typingCursorMoveEnded()
            } else if fire || key.cell.insetBy(dx: -40, dy: -40).contains(touch.location(in: self)) {
                perform(.space)
            }
        default:
            break
        }
    }

    private func beginTrackpad(at x: CGFloat) {
        guard !trackpadOn else { return }
        trackpadOn = true
        trackX = x
        trackRemainder = 0
        if hapticsOn { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
        // Like the system keyboard, the key faces go blank while the space bar moves the cursor.
        for row in rows {
            for key in row {
                key.label.alpha = 0
                key.icon.alpha = 0
                key.view.backgroundColor = Self.specialColor
            }
        }
        spaceTag.alpha = 0
    }

    private func endTrackpad() {
        trackpadTimer?.invalidate()
        trackpadTimer = nil
        guard trackpadOn else { return }
        trackpadOn = false
        for row in rows {
            for key in row {
                key.label.alpha = 1
                key.icon.alpha = 1
                key.view.backgroundColor = normalColor(key)
            }
        }
        spaceTag.alpha = 1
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
            delegate?.typingSpace()
        case .enter:
            delegate?.typingReturn()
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
