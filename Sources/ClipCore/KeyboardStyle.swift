// Custom KB. Author: Kamal Ahmed.
import Foundation

/// The user's own sizes and colours for the keyboard. Kept beside the clip log,
/// so the app and the keyboard share one look when they share a folder.
///
/// Values are stored by name, so a file written by an older build still loads
/// and anything it lacks falls back to its default.
struct KeyboardStyle: Codable, Equatable {

    /// Every adjustable size, in points unless noted.
    enum Metric: String, CaseIterable, Identifiable {
        case keyHeight, keyGap, rowGap, cornerRadius
        case letterSize, capsSize, hintSize
        case sideMargin, topInset, bottomInset
        case outlineWidth, keyOpacity, backgroundStrength
        case rgbRed, rgbGreen, rgbBlue, rgbSpeed, splitGap

        var id: String { rawValue }

        var title: String {
            switch self {
            case .keyHeight: return "Key Height"
            case .keyGap: return "Gap Between Keys"
            case .rowGap: return "Gap Between Rows"
            case .cornerRadius: return "Key Corners"
            case .letterSize: return "Lowercase Letters"
            case .capsSize: return "Capital Letters"
            case .hintSize: return "Corner Symbols"
            case .sideMargin: return "Side Margin"
            case .topInset: return "Space Above"
            case .bottomInset: return "Space Below"
            case .outlineWidth: return "Key Outline"
            case .keyOpacity: return "Key Opacity"
            case .backgroundStrength: return "Background Strength"
            case .rgbRed: return "RGB Red"
            case .rgbGreen: return "RGB Green"
            case .rgbBlue: return "RGB Blue"
            case .rgbSpeed: return "RGB Speed"
            case .splitGap: return "Split Gap"
            }
        }

        var range: ClosedRange<Double> {
            switch self {
            case .keyHeight: return 30...64
            case .keyGap: return 0...14
            case .rowGap: return 0...20
            case .cornerRadius: return 0...26
            case .letterSize, .capsSize: return 12...40
            case .hintSize: return 6...18
            case .sideMargin: return 0...24
            case .topInset, .bottomInset: return 0...40
            case .outlineWidth: return 0...4
            case .keyOpacity: return 0.05...1
            case .backgroundStrength: return 0...1
            case .rgbRed, .rgbGreen, .rgbBlue: return 0...255
            case .rgbSpeed: return 0.1...4
            case .splitGap: return 20...360
            }
        }

        var standard: Double {
            switch self {
            case .keyHeight: return 44
            case .keyGap: return 4.5
            case .rowGap: return 6
            case .cornerRadius: return 8.5
            case .letterSize, .capsSize: return 25
            case .hintSize: return 10
            case .sideMargin: return 3
            case .topInset: return 4
            case .bottomInset: return 2
            case .outlineWidth: return 0
            case .keyOpacity: return 1
            case .backgroundStrength: return 0.56
            case .rgbRed: return 0
            case .rgbGreen: return 200
            case .rgbBlue: return 255
            case .rgbSpeed: return 1
            case .splitGap: return 90
            }
        }

        /// The smallest change a slider makes.
        var step: Double {
            switch self {
            case .keyOpacity, .backgroundStrength: return 0.01
            case .outlineWidth: return 0.25
            case .rgbRed, .rgbGreen, .rgbBlue, .splitGap: return 1
            case .rgbSpeed: return 0.1
            default: return 0.5
            }
        }

        /// Shown as a percentage rather than points.
        var isFraction: Bool { self == .keyOpacity || self == .backgroundStrength }
    }

    /// Every adjustable colour. Unset means the standard look.
    enum Paint: String, CaseIterable, Identifiable {
        case key, text, outline, background

        var id: String { rawValue }

        var title: String {
            switch self {
            case .key: return "Key Colour"
            case .text: return "Letter Colour"
            case .outline: return "Outline Colour"
            case .background: return "Background Colour"
            }
        }
    }

    static let fileName = "keyboard-style.json"

    private var numbers: [String: Double] = [:]
    /// Colours as six hex digits, such as "1C1C1E".
    private var colours: [String: String] = [:]

    subscript(metric: Metric) -> Double {
        get {
            let value = numbers[metric.rawValue] ?? metric.standard
            return min(max(value, metric.range.lowerBound), metric.range.upperBound)
        }
        set {
            let stepped = (newValue / metric.step).rounded() * metric.step
            numbers[metric.rawValue] = min(max(stepped, metric.range.lowerBound), metric.range.upperBound)
        }
    }

    subscript(paint: Paint) -> String? {
        get { colours[paint.rawValue] }
        set { colours[paint.rawValue] = newValue }
    }

    /// The extra character keys on the bottom row, in order. Empty means none.
    /// At most four, so the space bar stays usable.
    var bottomKeys: String {
        get { colours["bottomKeys"] ?? "@?." }
        set { colours["bottomKeys"] = String(newValue.filter { !$0.isWhitespace }.prefix(4)) }
    }

    /// Key lighting: the letters and key outlines take on a colour that can move.
    enum Lighting: String, CaseIterable, Identifiable {
        case off, solid, breathe, cycle, wave, fluid

        var id: String { rawValue }

        var title: String {
            switch self {
            case .off: return "Off"
            case .solid: return "Solid (Your RGB)"
            case .breathe: return "Breathing (Your RGB)"
            case .cycle: return "Colour Cycle"
            case .wave: return "Rainbow Wave"
            case .fluid: return "Fluid"
            }
        }

        var isMoving: Bool { self != .off && self != .solid }
    }

    /// Splitting the keys into a left and a right half.
    enum Split: String, CaseIterable, Identifiable {
        case off, landscape, always

        var id: String { rawValue }

        var title: String {
            switch self {
            case .off: return "Off"
            case .landscape: return "In Landscape"
            case .always: return "Always"
            }
        }
    }

    /// How much of the keyboard the lighting colours.
    enum LightingCover: String, CaseIterable, Identifiable {
        case everything, keys, letters

        var id: String { rawValue }

        var title: String {
            switch self {
            case .everything: return "Whole Keyboard"
            case .keys: return "Keys"
            case .letters: return "Letters and Outlines"
            }
        }
    }

    var lightingCover: LightingCover {
        get { LightingCover(rawValue: colours["lightingCover"] ?? "") ?? .everything }
        set { colours["lightingCover"] = newValue.rawValue }
    }

    var lighting: Lighting {
        get { Lighting(rawValue: colours["lighting"] ?? "") ?? .off }
        set { colours["lighting"] = newValue.rawValue }
    }

    var split: Split {
        get { Split(rawValue: colours["split"] ?? "") ?? .off }
        set { colours["split"] = newValue.rawValue }
    }

    static func load(from directory: URL) -> KeyboardStyle {
        let url = directory.appendingPathComponent(fileName)
        guard let data = try? Data(contentsOf: url),
              let style = try? JSONDecoder().decode(KeyboardStyle.self, from: data) else { return KeyboardStyle() }
        return style
    }

    func save(to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: directory.appendingPathComponent(Self.fileName), options: .atomic)
    }
}
