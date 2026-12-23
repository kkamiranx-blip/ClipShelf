// Custom KB. Author: Kamal Ahmed.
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
    /// A fast space-bar drag: jump this many words.
    func typingMoveCursor(byWords count: Int)
    /// Swap the character just typed for the one picked from a key's hold menu.
    func typingReplaceLast(with text: String)
    func typingCursorMoveEnded()
    /// The language key: switch between English and Arabic.
    func typingToggleLanguage()
    /// The emoji key: show the emoji panel in place of the keys.
    func typingShowEmoji()
}

extension UIColor {
    /// A colour from six hex digits, such as "1C1C1E". Nil if the text is not that.
    convenience init?(hex: String) {
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
        self.init(red: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                  blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }

    /// Six hex digits for this colour, ignoring its opacity.
    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        func part(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "%02X%02X%02X", part(r), part(g), part(b))
    }
}

/// The typing keys: English and Arabic layouts, drawn in the user's own sizes and colours.
///
/// One view handles every touch itself instead of using a button per key. That
/// keeps memory low and lets a touch that lands between keys go to the nearest one.
final class TypingView: UIView {

    enum Action: Equatable {
        case char(String), shift, delete, symbols, altSymbols, letters, space, enter, language, emoji
    }

    private enum Page { case letters, symbols, altSymbols }

    private final class Key {
        let action: Action
        /// Width in tenths of the usable keyboard width.
        let units: CGFloat
        let view = UIView()
        let label = UILabel()
        let icon = UIImageView()
        /// The small symbol in the corner: swipe up on the key, or hold it, to type it.
        var hint: UILabel?
        /// The fill the lighting gives this key, if lighting colours the keys.
        var lit: UIColor?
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
    /// The user's sizes and colours. Setting it redraws the keys at once.
    var style = KeyboardStyle() {
        didSet {
            guard oldValue != style else { return }
            if oldValue.bottomKeys != style.bottomKeys || batching { return rebuild() }
            updateLightingClock()
            restyle()
            refreshLabels()
            setNeedsLayout()
        }
    }
    /// Arabic letters instead of English ones.
    var arabic = false {
        didSet { if oldValue != arabic { rebuild() } }
    }
    private var keyGap: CGFloat { CGFloat(style[.keyGap]) / 2 }
    private var rowGap: CGFloat { CGFloat(style[.rowGap]) }
    private var radius: CGFloat { CGFloat(style[.cornerRadius]) }
    private var sideMargin: CGFloat { CGFloat(style[.sideMargin]) }
    private var isUpper: Bool { page == .letters && shifted && !arabic }
    /// The small swipe-up symbols in the key corners.
    var showsHints = true {
        didSet { if oldValue != showsHints { rebuild() } }
    }
    /// The EN / ع key on the bottom row. The language can still be switched from the menu.
    var showsLanguageKey = true {
        didSet { if oldValue != showsLanguageKey { rebuild() } }
    }
    var clicksOn = true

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
    private var trackX: CGFloat = 0
    private var trackRemainder: CGFloat = 0
    private var trackpadOn = false
    private var trackpadTimer: Timer?
    private var trackTime: TimeInterval = 0
    private var wordRemainder: CGFloat = 0
    private let tick = UISelectionFeedbackGenerator()

    // Hold a key for its extra characters: a symbol first, then accents.
    private static let alternates: [String: [String]] = [
        "q": ["%"], "w": ["\\"], "e": ["|", "è", "é", "ê", "ë", "ē", "ę"], "r": ["="], "t": ["["],
        "y": ["]", "ÿ"], "u": ["<", "û", "ü", "ù", "ú", "ū"], "i": [">", "î", "ï", "í", "ī", "ì"],
        "o": ["{", "ô", "ö", "ò", "ó", "œ", "ø", "õ"], "p": ["}"],
        "a": ["@", "à", "á", "â", "ä", "æ", "ã", "å"], "s": ["#", "ß", "ś", "š"], "d": ["$"], "f": ["_"],
        "g": ["&"], "h": ["-"], "j": ["+"], "k": ["("], "l": [")", "ł"],
        "z": ["*", "ž", "ź", "ż"], "x": ["\""], "c": ["'", "ç", "ć", "č"], "v": [":"], "b": [";"],
        "n": ["!", "ñ", "ń"], "m": ["?"],
        "1": ["!", "¹", "½"], "2": ["@", "²"], "3": ["#", "³"], "4": ["$", "€", "£"], "5": ["%", "‰"],
        "6": ["^"], "7": ["&"], "8": ["*"], "9": ["("], "0": [")", "°"],
        "-": ["–", "—", "•"], "$": ["€", "£", "¥", "₩"], "\"": ["“", "”", "„"], "'": ["‘", "’"],
        "?": ["¿"], "!": ["¡"], ".": ["…"], "&": ["§"],
        "ا": ["أ", "إ", "آ", "ٱ"], "ي": ["ئ", "ى"], "ى": ["ئ", "ي"], "ء": ["ئ", "ؤ", "أ", "إ"], "ة": ["ه"],
        "ً": ["َ", "ُ", "ِ", "ّ", "ْ", "ٌ", "ٍ", "ً"], "و": ["ؤ"], "ه": ["ة"], "ل": ["لا"],
        "ك": ["گ"], "ب": ["پ"], "ج": ["چ"], "ف": ["ڤ"], "ز": ["ژ"], "،": [","], "؟": ["?"],
    ]
    private static let altCell: CGFloat = 38
    private var altTouch: UITouch?
    private var altTimer: Timer?
    /// Options in the order they are drawn, left to right.
    private var altOptions: [String] = []
    private var altIndex = 0
    /// The symbol a swipe up on the held key types, and where that touch started.
    private var altSwipe: String?
    private var altStart = CGPoint.zero
    /// How far up a finger must travel before a swipe types the corner symbol.
    private static let swipeDistance: CGFloat = 26
    private let altBar = UIView()
    private var altLabels: [UILabel] = []

    // MARK: Look

    /// System key size, corner radius and single fill colour, with tighter gaps than
    /// the system keyboard: 4.5 pt between keys and 6 pt between rows.
    /// The number row is a little shorter than the letter rows.
    static let numberRowWeight: CGFloat = 0.89

    private static let letterColor = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.24) : .white
    }
    private static let specialColor = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.24)
            : UIColor(red: 0.67, green: 0.70, blue: 0.74, alpha: 0.8)
    }
    private static let pressedLetterColor = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.44)
            : UIColor(red: 0.69, green: 0.71, blue: 0.75, alpha: 1)
    }
    private static let wordFont = UIFont.systemFont(ofSize: 16, weight: .regular)
    private static let iconConfig = UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
        var config = UIButton.Configuration.plain()
        config.image = UIImage(systemName: "globe", withConfiguration: Self.iconConfig)
        config.baseForegroundColor = .label
        globeButton.configuration = config
        globeButton.backgroundColor = Self.specialColor
        globeButton.layer.cornerRadius = 8.5
        globeButton.layer.cornerCurve = .continuous
        globeButton.accessibilityLabel = "Next keyboard"
        globeButton.isHidden = true
        addSubview(globeButton)

        altBar.isHidden = true
        altBar.isUserInteractionEnabled = false
        altBar.backgroundColor = UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(white: 0.30, alpha: 1) : .white
        }
        altBar.layer.cornerRadius = 10
        altBar.layer.cornerCurve = .continuous
        altBar.layer.shadowColor = UIColor.black.cgColor
        altBar.layer.shadowOpacity = 0.3
        altBar.layer.shadowRadius = 6
        altBar.layer.shadowOffset = CGSize(width: 0, height: 2)
        altBar.layer.zPosition = 20
        addSubview(altBar)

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
        guard !capsLock, !arabic, page == .letters, shifted != on else { return }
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
        let punctuation = (arabic ? ".،؟!'" : ".,?!'").map { Key(.char(String($0)), units: 1.4) }
        var middle: [[Key]]
        switch page {
        case .letters where arabic:
            // The iOS Arabic layout: eleven letters in each of the first two rows and nine in the
            // third, then delete. There is no shift; the other letters are on hold menus.
            func narrow(_ text: String, units: CGFloat) -> [Key] {
                text.map { Key(.char(String($0)), units: units) }
            }
            middle = [
                narrow("ضصثقفغعهخحج", units: 10.0 / 11),
                narrow("شسيبلاتنمكة", units: 10.0 / 11),
                narrow("ءظطذدزروى", units: 10.0 / 11) + [Key(.delete, units: 20.0 / 11)],
            ]
            if showsNumberRow { middle.insert(digits, at: 0) }
        case .letters:
            middle = [
                chars("qwertyuiop"),
                chars("asdfghjkl"),
                [Key(.shift, units: 1.5)] + chars("zxcvbnm") + [Key(.delete, units: 1.5)],
            ]
            if showsNumberRow { middle.insert(digits, at: 0) }
        case .symbols:
            middle = [digits, chars(arabic ? "-/:؛()$&@\"" : "-/:;()$&@\"")]
            if showsNumberRow { middle.append(chars("[]{}#%^*+=")) }
            middle.append([Key(.altSymbols, units: 1.5)] + punctuation + [Key(.delete, units: 1.5)])
        case .altSymbols:
            middle = [chars("[]{}#%^*+="), chars("_\\|~<>€£¥•")]
            if showsNumberRow { middle.insert(digits, at: 0) }
            middle.append([Key(.symbols, units: 1.5)] + punctuation + [Key(.delete, units: 1.5)])
        }
        // Bottom row: 123, language, emoji, extra keys around a shorter space bar, return.
        // Arabic has the marks key (hold it for the others) where iOS puts it, right of the space bar.
        let extras = arabic ? [Key(.char("ً"), units: 0.95)]
                            : style.bottomKeys.map { Key(.char(String($0)), units: 0.85) }
        let roomy = extras.isEmpty
        let modeKey = Key(page == .letters ? .symbols : .letters, units: roomy ? 1.4 : 1.15)
        let language = Key(.language, units: roomy ? 1.1 : 0.9)
        let emoji = Key(.emoji, units: roomy ? 1.1 : 0.9)
        let enter = Key(.enter, units: roomy ? 2.2 : 1.5)
        let languageKeys = showsLanguageKey ? [language] : []
        let languageUnits: CGFloat = showsLanguageKey ? language.units : 0
        let extraUnits: CGFloat = extras.reduce(0) { $0 + $1.units }
        let globeUnits: CGFloat = showsGlobe ? 1.25 : 0
        let used: CGFloat = modeKey.units + languageUnits + emoji.units + enter.units + extraUnits + globeUnits
        let space = Key(.space, units: 10 - used)
        // In English the first extra key sits left of the space bar and the rest to its right.
        let leading = arabic ? [] : Array(extras.prefix(1))
        let trailing = arabic ? extras : Array(extras.dropFirst())
        var bottom: [Key] = [modeKey]
        bottom.append(contentsOf: languageKeys)
        bottom.append(emoji)
        bottom.append(contentsOf: leading)
        bottom.append(space)
        bottom.append(contentsOf: trailing)
        bottom.append(enter)
        return middle + [bottom]
    }

    /// Several settings can change together when the keyboard opens. Inside a batch the
    /// keys are rebuilt once at the end instead of once per setting, which keeps start-up fast.
    private var batching = false
    private var rebuildWaiting = false

    func batch(_ changes: () -> Void) {
        batching = true
        changes()
        batching = false
        if rebuildWaiting {
            rebuildWaiting = false
            rebuild()
        }
    }

    private func rebuild() {
        if batching {
            rebuildWaiting = true
            return
        }
        // Keys are about to be replaced, so let go of any finger still holding one.
        cancelAlternates()
        for (touch, key) in Array(active) { finish(touch, key: key, fire: false) }
        endTrackpad()
        spaceTag.removeFromSuperview()
        for row in rows { for key in row { key.view.removeFromSuperview() } }
        rows = makeRows()
        for row in rows {
            for key in row {
                key.view.isUserInteractionEnabled = false
                key.view.layer.cornerCurve = .continuous
                key.view.layer.shadowColor = UIColor.black.cgColor
                key.view.layer.shadowOffset = CGSize(width: 0, height: 1)
                key.view.layer.shadowRadius = 0
                if showsHints, case .char(let value) = key.action, let symbol = Self.alternates[value]?.first {
                    let hint = UILabel()
                    hint.text = symbol
                    key.view.addSubview(hint)
                    key.hint = hint
                }
                key.label.textAlignment = .center
                key.label.font = Self.wordFont   // letter keys get their size in refreshLabels
                key.icon.contentMode = .center
                key.icon.preferredSymbolConfiguration = Self.iconConfig
                key.view.addSubview(key.label)
                key.view.addSubview(key.icon)
                if key.action == .space { key.view.addSubview(spaceTag) }
                addSubview(key.view)
            }
        }
        globeButton.isHidden = !showsGlobe
        spaceTag.text = arabic ? "ع" : "EN"
        restyle()
        refreshLabels()
        setNeedsLayout()
    }

    /// Colours only. Runs when keys are built and when light or dark mode changes.
    private func restyle() {
        if style.lighting == .off {
            for row in rows { for key in row { key.lit = nil } }
        }
        let dark = traitCollection.userInterfaceStyle == .dark
        let text = textColor
        let outline = CGFloat(style[.outlineWidth])
        let outlineColor = (style[.outline].flatMap { UIColor(hex: $0) } ?? UIColor.label.withAlphaComponent(0.35))
            .resolvedColor(with: traitCollection).cgColor
        let hintFont = UIFont.systemFont(ofSize: CGFloat(style[.hintSize]), weight: .medium)
        for row in rows {
            for key in row {
                key.view.backgroundColor = normalColor(key)
                key.view.layer.cornerRadius = radius
                key.view.layer.borderWidth = outline
                key.view.layer.borderColor = outlineColor
                // Flat in dark mode; light keys sit on a hairline shadow, as on the system keyboard.
                key.view.layer.shadowOpacity = dark || customKeyColor != nil ? 0 : 0.18
                let prominent = key.action == .enter && returnProminent
                key.icon.tintColor = prominent ? .white : text
                key.label.textColor = text
                key.hint?.font = hintFont
                key.hint?.textColor = text.withAlphaComponent(0.5)
            }
        }
        spaceTag.textColor = text.withAlphaComponent(0.6)
        applyLighting()
        globeButton.backgroundColor = Self.specialColor
    }

    /// The user's own key colour with their opacity, if they set one.
    private var customKeyColor: UIColor? {
        style[.key].flatMap { UIColor(hex: $0) }?.withAlphaComponent(CGFloat(style[.keyOpacity]))
    }

    private var textColor: UIColor {
        style[.text].flatMap { UIColor(hex: $0) } ?? .label
    }

    private func normalColor(_ key: Key) -> UIColor {
        if key.action == .enter && returnProminent { return .systemBlue }
        if let lit = key.lit { return lit }
        if let custom = customKeyColor { return custom }
        return key.isSpecial ? Self.specialColor : Self.letterColor
    }

    private var pressedColor: UIColor {
        guard let custom = customKeyColor else { return Self.pressedLetterColor }
        // A pressed key shows a lighter wash of the same colour.
        return custom.withAlphaComponent(CGFloat(style[.keyOpacity]) * 0.55)
    }

    /// Text and icons only, so a shift change costs almost nothing.
    private func refreshLabels() {
        let upper = isUpper
        let lowerFont = UIFont.systemFont(ofSize: CGFloat(style[.letterSize]), weight: .regular)
        let capsFont = UIFont.systemFont(ofSize: CGFloat(style[.capsSize]), weight: .regular)
        for row in rows {
            for key in row {
                switch key.action {
                case .char(let value):
                    let capital = upper && value.uppercased() != value
                    // A combining mark needs something to sit on to be visible.
                    let isMark = value.unicodeScalars.first?.properties.generalCategory == .nonspacingMark
                    key.label.text = isMark ? "◌" + value : (upper ? value.uppercased() : value)
                    key.label.font = capital ? capsFont : lowerFont
                case .space: key.label.text = nil
                case .symbols: key.label.text = arabic ? "١٢٣" : "123"
                case .emoji: key.icon.image = UIImage(systemName: "face.smiling")
                case .altSymbols: key.label.text = "#+="
                case .letters: key.label.text = arabic ? "أ ب" : "ABC"
                case .language: key.label.text = arabic ? "EN" : "ع"
                case .shift:
                    let name = capsLock ? "capslock.fill" : (shifted ? "shift.fill" : "shift")
                    key.icon.image = UIImage(systemName: name)
                case .delete: key.icon.image = UIImage(systemName: "delete.left")
                case .enter: key.icon.image = UIImage(systemName: returnSymbol)
                }
            }
        }
    }

    // MARK: RGB lighting

    private var lightingClock: CADisplayLink?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateLightingClock()
    }

    /// The clock runs only while moving lighting is on and the keys are on screen.
    private func updateLightingClock() {
        let wanted = style.lighting.isMoving && window != nil
        if wanted && lightingClock == nil {
            let clock = CADisplayLink(target: self, selector: #selector(lightingTick))
            clock.preferredFramesPerSecond = 20
            clock.add(to: .main, forMode: .common)
            lightingClock = clock
        } else if !wanted, let clock = lightingClock {
            clock.invalidate()
            lightingClock = nil
        }
    }

    @objc private func lightingTick() {
        applyLighting()
    }

    /// The lighting colour at one spot (x and y from 0 to 1) at time `t`.
    static func lightColor(_ mode: KeyboardStyle.Lighting, base: UIColor, t: Double, x: Double, y: Double) -> UIColor {
        func hue(_ value: Double) -> CGFloat {
            CGFloat((value.truncatingRemainder(dividingBy: 1) + 1).truncatingRemainder(dividingBy: 1))
        }
        switch mode {
        case .off, .solid:
            return base
        case .breathe:
            return base.withAlphaComponent(CGFloat(0.35 + 0.65 * (0.5 + 0.5 * sin(t * 2))))
        case .cycle:
            return UIColor(hue: hue(t * 0.12), saturation: 1, brightness: 1, alpha: 1)
        case .wave:
            return UIColor(hue: hue(x - t * 0.25), saturation: 1, brightness: 1, alpha: 1)
        case .fluid:
            // Two slow waves crossing, so the colour drifts rather than marches.
            let flow = 0.5 + 0.25 * sin(x * 4 + t * 0.9) + 0.25 * sin(y * 3 - t * 0.6 + x * 2)
            return UIColor(hue: hue(flow + t * 0.05), saturation: 0.9, brightness: 1, alpha: 1)
        }
    }

    static func lightBase(_ style: KeyboardStyle) -> UIColor {
        UIColor(red: CGFloat(style[.rgbRed]) / 255, green: CGFloat(style[.rgbGreen]) / 255,
                blue: CGFloat(style[.rgbBlue]) / 255, alpha: 1)
    }

    /// Colours the keys for the current moment, by how much the lighting covers.
    private func applyLighting() {
        let mode = style.lighting
        guard mode != .off, bounds.width > 0 else {
            if rows.first?.first?.lit != nil {
                for row in rows { for key in row { key.lit = nil } }
            }
            return
        }
        let cover = style.lightingCover
        let base = Self.lightBase(style)
        let t = CACurrentMediaTime() * style[.rgbSpeed]
        let outline = CGFloat(style[.outlineWidth])
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for row in rows {
            for key in row {
                let x = Double(key.view.frame.midX / bounds.width)
                let y = Double(key.view.frame.midY / max(bounds.height, 1))
                let color = Self.lightColor(mode, base: base, t: t, x: x, y: y)
                let prominent = key.action == .enter && returnProminent
                let held = active.values.contains { $0 === key }
                switch cover {
                case .letters:
                    key.lit = nil
                    key.label.textColor = color
                    key.icon.tintColor = prominent ? .white : color
                    key.hint?.textColor = color.withAlphaComponent(0.6)
                    key.view.layer.borderColor = color.cgColor
                    key.view.layer.borderWidth = max(outline, 1.2)
                case .keys:
                    // Each key glows in its colour; dark letters read on the bright fill.
                    key.lit = color
                    if !held && !prominent { key.view.backgroundColor = color }
                    key.label.textColor = .black
                    key.icon.tintColor = prominent ? .white : .black
                    key.hint?.textColor = UIColor.black.withAlphaComponent(0.55)
                    key.view.layer.borderWidth = outline
                case .everything:
                    // The whole keyboard is lit from behind; keys are smoked glass over it.
                    let glass = UIColor.black.withAlphaComponent(0.32)
                    key.lit = glass
                    if !held && !prominent { key.view.backgroundColor = glass }
                    key.label.textColor = .white
                    key.icon.tintColor = .white
                    key.hint?.textColor = UIColor.white.withAlphaComponent(0.65)
                    key.view.layer.borderColor = UIColor.white.withAlphaComponent(0.28).cgColor
                    key.view.layer.borderWidth = max(outline, 0.5)
                }
            }
        }
        CATransaction.commit()
    }

    /// Whether the keys are split into two halves right now.
    private var isSplit: Bool {
        switch style.split {
        case .off: return false
        case .always: return true
        case .landscape: return bounds.width > 500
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
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        // Five rows means the top one is digits, which is drawn a little shorter.
        let weights: [CGFloat] = rows.indices.map { $0 == 0 && rows.count == 5 ? Self.numberRowWeight : 1 }
        let unitHeight = bounds.height / weights.reduce(0, +)
        // A split takes its gap out of the middle; keys right of centre move over by it.
        let gap = isSplit ? min(CGFloat(style[.splitGap]), bounds.width * 0.45) : 0
        let centre = (bounds.width - gap) / 2
        let unit = (bounds.width - gap - sideMargin * 2) / 10
        let trim = unit * 0.2
        rowBottoms = []
        var y: CGFloat = 0
        for (r, row) in rows.enumerated() {
            let rowHeight = unitHeight * weights[r]
            rowBottoms.append(y + rowHeight)
            let insetY = min(rowGap, rowHeight * 0.4) / 2
            let isBottom = r == rows.count - 1
            let globeUnits: CGFloat = isBottom && showsGlobe ? 1.25 : 0
            let total = row.reduce(0) { $0 + $1.units } + globeUnits
            var x = sideMargin + (10 - total) / 2 * unit
            for (i, key) in row.enumerated() {
                let width = key.units * unit
                key.cell = CGRect(x: x, y: y, width: width, height: rowHeight)
                if gap > 0 {
                    if key.action == .space, key.cell.minX < centre, key.cell.maxX > centre {
                        key.cell.size.width += gap          // the space bar bridges the gap
                    } else if key.cell.midX > centre + 0.5 {
                        key.cell.origin.x += gap
                    }
                }
                var frame = key.cell.insetBy(dx: keyGap, dy: insetY)
                // Shift and delete are drawn narrower than their touch area, leaving a gap to the letters.
                if !isBottom && arabic && page == .letters {
                    // Delete keeps its own width at the right edge, with a gap after the letters.
                    if key.action == .delete {
                        frame.origin.x += unit * 0.6
                        frame.size.width -= unit * 0.6
                    }
                } else if !isBottom {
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
                    roundedRect: key.view.bounds, cornerRadius: radius).cgPath
                if let hint = key.hint {
                    hint.sizeToFit()
                    hint.frame.origin = CGPoint(x: frame.width - hint.frame.width - 4, y: 1.5)
                }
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
                        .insetBy(dx: keyGap, dy: insetY)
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
        // The system keyboard only brightens a pressed key; nothing moves.
        key.view.backgroundColor = on ? pressedColor : normalColor(key)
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
        cancelAlternates()   // a new finger closes an open hold menu without picking from it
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
                trackpadTimer?.invalidate()
                trackpadTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self = self, let held = self.spaceTouch else { return }
                        self.beginTrackpad(at: held.location(in: self).x)
                    }
                }
            case .enter:
                break   // fires when the finger lifts, so a brush past it does nothing
            default:
                // Letters go in the moment the finger lands, so a press is never lost or late.
                let upper = isUpper
                perform(key.action)
                if case .char(let value) = key.action {
                    armAlternates(for: key, value: value, upper: upper, touch: touch)
                }
            }
        }
        haptic.prepare()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let held = altTouch, touches.contains(held) {
            if !altBar.isHidden {
                selectAlternate(at: held.location(in: self).x)
            } else if let symbol = altSwipe, isSwipeUp(to: held.location(in: self)) {
                // Swipe up: the letter just typed becomes the symbol in the key's corner.
                cancelAlternates()
                delegate?.typingReplaceLast(with: symbol)
                if hapticsOn { tick.selectionChanged() }
            }
        }
        guard let space = spaceTouch, touches.contains(space) else { return }
        // The cursor drag starts only after a hold. A thumb that slides during a quick
        // tap must still type a space.
        guard trackpadOn else { return }
        let x = space.location(in: self).x
        let dx = x - trackX
        let speed = abs(dx) / CGFloat(max(space.timestamp - trackTime, 0.001))
        trackX = x
        trackTime = space.timestamp
        if speed > 850 {
            // A fast sweep jumps a word at a time.
            trackRemainder = 0
            wordRemainder += dx
            let words = Int(wordRemainder / 26)
            if words != 0 {
                wordRemainder -= CGFloat(words) * 26
                // Arabic runs right to left, so a drag to the right moves back through the text.
                delegate?.typingMoveCursor(byWords: arabic ? -words : words)
                if hapticsOn { tick.selectionChanged() }
            }
        } else {
            // A slow drag steps one character at a time, with a tick for each.
            wordRemainder = 0
            trackRemainder += dx
            let moves = Int(trackRemainder / 8)
            if moves != 0 {
                trackRemainder -= CGFloat(moves) * 8
                delegate?.typingMoveCursor(by: arabic ? -moves : moves)
                if hapticsOn { tick.selectionChanged() }
            }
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
        cancelAlternates()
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
            guard touch === altTouch else { break }
            if !altBar.isHidden, altOptions.indices.contains(altIndex) {
                delegate?.typingReplaceLast(with: altOptions[altIndex])
            }
            cancelAlternates()
        }
    }

    // MARK: Hold menu

    private func armAlternates(for key: Key, value: String, upper: Bool, touch: UITouch) {
        guard let base = Self.alternates[value] else { return }
        let options = upper ? base.map { $0.uppercased() } : base
        altTouch = touch
        altSwipe = options.first
        altStart = touch.location(in: self)
        altTimer = Timer.scheduledTimer(withTimeInterval: 0.38, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self = self, let held = self.altTouch, self.active[held] === key else { return }
                self.showAlternates(options, above: key, fingerX: held.location(in: self).x)
            }
        }
    }

    private func showAlternates(_ options: [String], above key: Key, fingerX: CGFloat) {
        let cell = Self.altCell
        let width = CGFloat(options.count) * cell + 8
        let height: CGFloat = 46
        let frame = key.view.frame
        // The first option sits right above the key, so lifting without sliding picks it.
        var minX = frame.midX - cell / 2 - 4
        var ordered = options
        if minX + width > bounds.width - 2 {
            let leftward = frame.midX + cell / 2 + 4 - width
            if leftward >= 2 {
                minX = leftward
                ordered = options.reversed()
            } else {
                minX = max(2, bounds.width - 2 - width)
            }
        }
        altOptions = ordered
        altBar.frame = CGRect(x: minX, y: frame.minY - height - 4, width: width, height: height)
        altLabels.forEach { $0.removeFromSuperview() }
        altLabels = ordered.enumerated().map { i, text in
            let label = UILabel(frame: CGRect(x: 4 + CGFloat(i) * cell, y: 4, width: cell, height: height - 8))
            label.text = text
            label.textAlignment = .center
            label.font = .systemFont(ofSize: 22)
            label.layer.cornerRadius = 7
            label.layer.cornerCurve = .continuous
            label.layer.masksToBounds = true
            altBar.addSubview(label)
            return label
        }
        altBar.isHidden = false
        altIndex = -1
        selectAlternate(at: fingerX)
        if hapticsOn { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    }

    private func selectAlternate(at x: CGFloat) {
        guard !altOptions.isEmpty else { return }
        let raw = Int(floor((x - altBar.frame.minX - 4) / Self.altCell))
        let index = min(max(raw, 0), altOptions.count - 1)
        guard index != altIndex else { return }
        if altIndex >= 0 && hapticsOn { tick.selectionChanged() }
        altIndex = index
        for (i, label) in altLabels.enumerated() {
            label.backgroundColor = i == index ? .systemBlue : .clear
            label.textColor = i == index ? .white : .label
        }
    }

    /// A deliberate upward flick: far enough, and clearly more up than sideways,
    /// so ordinary typing drift never turns a letter into a symbol.
    private func isSwipeUp(to point: CGPoint) -> Bool {
        let up = altStart.y - point.y
        return up > Self.swipeDistance && up > abs(point.x - altStart.x) * 1.5
    }

    private func cancelAlternates() {
        altTimer?.invalidate()
        altTimer = nil
        altTouch = nil
        altSwipe = nil
        altBar.isHidden = true
    }

    private func beginTrackpad(at x: CGFloat) {
        guard !trackpadOn else { return }
        trackpadOn = true
        trackX = x
        trackTime = CACurrentMediaTime()
        trackRemainder = 0
        wordRemainder = 0
        if hapticsOn { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
        // Like the system keyboard, the key faces go blank while the space bar moves the cursor.
        for row in rows {
            for key in row {
                key.label.alpha = 0
                key.icon.alpha = 0
                key.hint?.alpha = 0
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
                key.hint?.alpha = 1
                key.view.backgroundColor = normalColor(key)
            }
        }
        spaceTag.alpha = 1
    }

    private func perform(_ action: Action) {
        switch action {
        case .char(let value):
            let out = isUpper ? value.uppercased() : value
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
        case .language:
            delegate?.typingToggleLanguage()
        case .emoji:
            delegate?.typingShowEmoji()
        case .shift, .delete:
            break
        }
    }
}

/// Pictures of the real keyboard in each preset. The actual key view is drawn into
/// an image, so a picture shows exactly what the preset gives: letters, shapes,
/// spacing and colours.
@MainActor
enum PresetPhoto {
    private static let keys: TypingView = {
        let view = TypingView()
        view.overrideUserInterfaceStyle = .dark
        return view
    }()
    private static let cache = NSCache<NSString, UIImage>()

    /// Call when the user's own sizes change, since every picture includes them.
    static func reset() {
        cache.removeAllObjects()
    }

    static func image(for preset: KeyboardPreset, base: KeyboardStyle, width: CGFloat) -> UIImage {
        let name = "\(preset.name)|\(Int(width))" as NSString
        if let cached = cache.object(forKey: name) { return cached }
        var style = base
        preset.apply(to: &style)

        // Laid out at a real phone width, then scaled down, so proportions are true.
        let fullWidth: CGFloat = 440
        let keysHeight = CGFloat(style[.keyHeight] + style[.rowGap]) * (4 + TypingView.numberRowWeight)
        let full = CGSize(width: fullWidth, height: keysHeight + 12)
        let container = UIView(frame: CGRect(origin: .zero, size: full))
        container.overrideUserInterfaceStyle = .dark
        container.backgroundColor = UIColor(white: 0.2, alpha: 1)   // stands in for the system backdrop
        let shade = UIView(frame: container.bounds)
        let tint = style[.background].flatMap { UIColor(hex: $0) } ?? .black
        shade.backgroundColor = tint.withAlphaComponent(CGFloat(style[.backgroundStrength]))
        container.addSubview(shade)
        keys.style = style
        keys.frame = CGRect(x: 0, y: 6, width: fullWidth, height: keysHeight)
        container.addSubview(keys)
        container.layoutIfNeeded()

        let scale = width / fullWidth
        let size = CGSize(width: width, height: (full.height * scale).rounded())
        let image = UIGraphicsImageRenderer(size: size).image { context in
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 12).addClip()
            context.cgContext.scaleBy(x: scale, y: scale)
            container.layer.render(in: context.cgContext)
        }
        keys.removeFromSuperview()
        cache.setObject(image, forKey: name)
        return image
    }
}

/// Lighting behind the whole keyboard: a colour or a moving rainbow that fills
/// everything, with the keys and the top bar sitting on top of it.
final class LightingBackdrop: UIView {
    var style = KeyboardStyle() {
        didSet {
            guard oldValue != style else { return }
            refresh()
        }
    }
    private var clock: CADisplayLink?

    override class var layerClass: AnyClass { CAGradientLayer.self }

    private var gradient: CAGradientLayer? { layer as? CAGradientLayer }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isHidden = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        refresh()
    }

    private var isOn: Bool {
        style.lighting != .off && style.lightingCover == .everything
    }

    private func refresh() {
        isHidden = !isOn
        let wanted = isOn && style.lighting.isMoving && window != nil
        if wanted && clock == nil {
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.preferredFramesPerSecond = 20
            link.add(to: .main, forMode: .common)
            clock = link
        } else if !wanted, let link = clock {
            link.invalidate()
            clock = nil
        }
        tick()
    }

    @objc private func tick() {
        guard isOn, let gradient = gradient else { return }
        let mode = style.lighting
        let base = TypingView.lightBase(style)
        let t = CACurrentMediaTime() * style[.rgbSpeed]
        // Seven colour stops across the keyboard, each taken from the same lighting rule the keys use.
        let stops = (0...6).map { Double($0) / 6 }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.colors = stops.map { TypingView.lightColor(mode, base: base, t: t, x: $0, y: $0).cgColor }
        if mode == .fluid {
            // The direction of the gradient turns slowly, which gives the flowing look.
            let angle = t * 0.35
            gradient.startPoint = CGPoint(x: 0.5 - 0.5 * cos(angle), y: 0.5 - 0.5 * sin(angle))
            gradient.endPoint = CGPoint(x: 0.5 + 0.5 * cos(angle), y: 0.5 + 0.5 * sin(angle))
        } else {
            gradient.startPoint = CGPoint(x: 0, y: 0.5)
            gradient.endPoint = CGPoint(x: 1, y: 0.5)
        }
        CATransaction.commit()
    }
}
