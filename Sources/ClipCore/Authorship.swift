// Custom KB. Author: Kamal Ahmed.
import Foundation

/// Who made this app. Shown at the bottom of the app and in the keyboard's menu,
/// and written into each built product's Info.plist.
enum Authorship {
    static let appName = "Custom KB"
    static let author = "Kamal Ahmed"
    static let line = "Author: Kamal Ahmed"
    static let credits = "Design and development: Kamal Ahmed"
    static let repository = "https://github.com/kkamiranx-blip/ClipShelf"

    /// What the app does, for the Features screen. (symbol, title, detail)
    static let features: [(symbol: String, title: String, detail: String)] = [
        ("keyboard", "A full keyboard", "English and Arabic layouts with a number row, a language key and an emoji key."),
        ("list.clipboard", "Clipboard log", "Everything you copy while the keyboard or app is open, with Favorites and Snippets. Tap a clip to type it."),
        ("slider.horizontal.3", "Live adjustments", "Sliders for key height, gaps, corners, letter sizes, margins and more. The keys change as you drag."),
        ("swatchpalette", "101 presets", "Ready-made looks shown as real keyboard pictures: dark, light, glass, editor themes, neon and more."),
        ("paintpalette", "Your own colours", "Pick the key, letter, outline and background colours."),
        ("light.max", "RGB lighting", "Solid, breathing, cycle, wave and fluid lighting across the whole keyboard, the keys or just the letters."),
        ("rectangle.split.2x1", "Split layout", "Split the keys into two halves, always or only in landscape, with an adjustable gap."),
        ("face.smiling", "Emoji", "An emoji panel, an emoji bar, and fixed emoji of your choice."),
        ("character.textbox", "Key symbols", "A symbol in each key's corner: swipe up to type it, or hold the key for accents."),
        ("arrow.left.and.right", "Cursor control", "Hold the space bar and drag to move by letter; sweep fast to jump by word."),
        ("textformat.abc", "Typing help", "Word suggestions, light auto-correction, your iOS text replacements and bottom-row keys you choose."),
        ("lock.shield", "Private", "No network code. Nothing you type is stored. The clipboard log stays on this device and can be switched off."),
    ]
}
