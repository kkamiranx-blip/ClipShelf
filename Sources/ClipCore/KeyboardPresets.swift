// Custom KB. Author: Kamal Ahmed.
import Foundation

/// Ready-made looks for the keyboard. These are this app's own approximations of
/// popular keyboard and editor themes, not copies of any other app's artwork.
struct KeyboardPreset: Identifiable {
    let category: String
    let name: String
    /// Colours as six hex digits; nil keeps the standard look for that part.
    let background: String?
    let key: String?
    let text: String?
    let outline: String?
    /// Sizes and strengths this preset sets. Anything not listed is left as the user has it.
    let numbers: [KeyboardStyle.Metric: Double]

    var id: String { name }

    /// Applies the preset on top of the user's current sizes.
    func apply(to style: inout KeyboardStyle) {
        // Colour-related settings always start from the standard look.
        for metric in [KeyboardStyle.Metric.cornerRadius, .outlineWidth, .keyOpacity, .backgroundStrength] {
            style[metric] = metric.standard
        }
        style[.background] = background
        style[.key] = key
        style[.text] = text
        style[.outline] = outline
        if background != nil { style[.backgroundStrength] = 1 }
        for (metric, value) in numbers { style[metric] = value }
    }

    private static func make(_ category: String, _ name: String, _ background: String?, _ key: String?,
                             _ text: String?, outline: String? = nil,
                             _ numbers: [KeyboardStyle.Metric: Double] = [:]) -> KeyboardPreset {
        KeyboardPreset(category: category, name: name, background: background, key: key, text: text,
                       outline: outline, numbers: numbers)
    }

    static let categories = ["System", "Android Style", "Dark", "Glass", "Light", "Editor Themes",
                             "Pastel", "Neon",
                             "Jewel Tones", "Colourful", "Retro", "Shapes", "Sizes"]

    static let all: [KeyboardPreset] = [
        make("System", "Custom KB Default", nil, nil, nil,
             [.keyHeight: 44, .keyGap: 4.5, .rowGap: 6, .letterSize: 25, .capsSize: 25]),
        make("System", "Apple Spacing", nil, nil, nil,
             [.keyHeight: 45, .keyGap: 6, .rowGap: 11, .backgroundStrength: 0]),
        make("System", "Classic iOS Dark", "2B2B2D", "6B6B6E", "FFFFFF", [.cornerRadius: 5, .keyGap: 6, .rowGap: 11]),
        make("System", "Classic iOS Light", "D1D5DB", "FFFFFF", "000000", [.cornerRadius: 5, .keyGap: 6, .rowGap: 11]),
        make("System", "Modern Light", "D4D7DD", "FFFFFF", "000000"),

        make("Android Style", "Gboard-Style Dark", "202124", "3C4043", "E8EAED", [.cornerRadius: 6, .keyGap: 5, .rowGap: 8]),
        make("Android Style", "Gboard-Style Light", "E8EAED", "FFFFFF", "202124", [.cornerRadius: 6, .keyGap: 5, .rowGap: 8]),
        make("Android Style", "Material Blue", "1A1C1E", "3A4A5F", "D6E3FF", [.cornerRadius: 22, .keyGap: 5]),
        make("Android Style", "Material Green", "191C19", "37493A", "D2E8D2", [.cornerRadius: 22, .keyGap: 5]),
        make("Android Style", "SwiftKey-Style Dark", "1B1B1B", "2E2E2E", "FFFFFF", [.cornerRadius: 4, .keyGap: 3, .rowGap: 4]),
        make("Android Style", "SwiftKey-Style Light", "ECEFF1", "FFFFFF", "263238", [.cornerRadius: 4, .keyGap: 3, .rowGap: 4]),
        make("Android Style", "Samsung-Style Dark", "000000", "2A2A2A", "FAFAFA", [.cornerRadius: 12, .keyGap: 5]),
        make("Android Style", "Pixel Pill", "1F1F1F", "303030", "E3E3E3", [.cornerRadius: 26, .keyGap: 6, .rowGap: 8]),

        make("Dark", "AMOLED Black", "000000", "1C1C1E", "FFFFFF"),
        make("Dark", "Black Outline", "000000", "000000", "FFFFFF", outline: "48484A", [.outlineWidth: 1]),
        make("Dark", "Midnight Blue", "0B1020", "1B2540", "DCE6FF"),
        make("Dark", "Graphite", "1C1C1E", "3A3A3C", "F2F2F7"),
        make("Dark", "Borderless Charcoal", "222222", "222222", "DDDDDD", [.keyGap: 0, .rowGap: 0]),
        make("Dark", "Slate", "1E293B", "334155", "F1F5F9"),
        make("Dark", "Carbon", "161616", "262626", "F4F4F4", [.cornerRadius: 2]),

        make("Glass", "Obsidian Glass", "000000", "FFFFFF", "FFFFFF", [.keyOpacity: 0.14, .backgroundStrength: 0.35]),
        make("Glass", "Smoke Glass", "000000", "FFFFFF", "FFFFFF", [.keyOpacity: 0.22, .backgroundStrength: 0.2]),
        make("Glass", "Frosted Outline", "000000", "FFFFFF", "FFFFFF", outline: "FFFFFF",
             [.keyOpacity: 0.08, .backgroundStrength: 0.3, .outlineWidth: 0.75]),

        make("Light", "Paper", "F5F5F0", "FFFFFF", "1C1C1E", outline: "D1D1D6", [.outlineWidth: 0.5]),
        make("Light", "Snow", "FFFFFF", "F2F2F7", "000000"),
        make("Light", "Light Outline", "FFFFFF", "FFFFFF", "000000", outline: "C7C7CC", [.outlineWidth: 1]),
        make("Light", "Cream", "FAF3E0", "FFF9EC", "4A3F35"),
        make("Light", "Sky", "DCEBFA", "FFFFFF", "0B3D6B"),

        make("Editor Themes", "Dracula", "282A36", "44475A", "F8F8F2"),
        make("Editor Themes", "Nord", "2E3440", "3B4252", "ECEFF4"),
        make("Editor Themes", "Nord Frost", "3B4252", "4C566A", "88C0D0"),
        make("Editor Themes", "Solarized Dark", "002B36", "073642", "93A1A1"),
        make("Editor Themes", "Solarized Light", "FDF6E3", "EEE8D5", "586E75"),
        make("Editor Themes", "Gruvbox Dark", "282828", "3C3836", "EBDBB2"),
        make("Editor Themes", "Gruvbox Light", "FBF1C7", "EBDBB2", "3C3836"),
        make("Editor Themes", "Monokai", "272822", "3E3D32", "F8F8F2"),
        make("Editor Themes", "One Dark", "282C34", "3E4451", "ABB2BF"),
        make("Editor Themes", "Tokyo Night", "1A1B26", "24283B", "C0CAF5"),
        make("Editor Themes", "Catppuccin Mocha", "1E1E2E", "313244", "CDD6F4"),
        make("Editor Themes", "Catppuccin Latte", "EFF1F5", "CCD0DA", "4C4F69"),
        make("Editor Themes", "Rosé Pine", "191724", "26233A", "E0DEF4"),
        make("Editor Themes", "Everforest", "2D353B", "3D484D", "D3C6AA"),
        make("Editor Themes", "GitHub Dark", "0D1117", "21262D", "C9D1D9"),

        make("Colourful", "Ocean", "0A2540", "14507A", "E0F4FF"),
        make("Colourful", "Forest", "10261A", "1F4D33", "E3F5E7"),
        make("Colourful", "Sunset", "2B1022", "7A2848", "FFE3D1"),
        make("Colourful", "Lavender", "2A2140", "4B3B78", "EDE4FF"),
        make("Colourful", "Rose Gold", "3A2A2A", "B76E79", "FFF1EC"),
        make("Colourful", "Mint", "0F2B26", "1E5C50", "D9FFF4"),
        make("Colourful", "Cyberpunk", "0D0221", "1A0B3B", "00F0FF", outline: "FF2A6D", [.outlineWidth: 1]),
        make("Colourful", "Hot Pink", "1A0010", "FF2D78", "FFFFFF"),
        make("Colourful", "Lemon", "FFF8C4", "FFE94A", "3A3000"),

        make("Retro", "Matrix", "000000", "001A00", "00FF41", outline: "003B00", [.outlineWidth: 1, .cornerRadius: 3]),
        make("Retro", "Terminal Amber", "000000", "1A1200", "FFB000", [.cornerRadius: 3]),
        make("Retro", "Typewriter", "EDE6D6", "2B2B2B", "F5F0E6", [.cornerRadius: 22, .keyGap: 6]),
        make("Retro", "Mechanical", "2B2B2B", "E8E4D9", "2B2B2B", outline: "1A1A1A", [.cornerRadius: 4, .outlineWidth: 1.5]),
        make("Retro", "Handheld Green", "CADC9F", "306230", "E0F8CF", [.cornerRadius: 3]),
        make("Retro", "Blueprint", "0B3C78", "0B3C78", "FFFFFF", outline: "FFFFFF", [.outlineWidth: 1]),

        make("Editor Themes", "Ayu Dark", "0A0E14", "1F2430", "B3B1AD"),
        make("Editor Themes", "Ayu Mirage", "1F2430", "2D3444", "CBCCC6"),
        make("Editor Themes", "Ayu Light", "FAFAFA", "EDEFF1", "5C6773"),
        make("Editor Themes", "Night Owl", "011627", "0B2942", "D6DEEB"),
        make("Editor Themes", "Palenight", "292D3E", "3A3F58", "A6ACCD"),
        make("Editor Themes", "Deep Ocean", "0F111A", "1A1C25", "8F93A2"),
        make("Editor Themes", "Kanagawa", "1F1F28", "2A2A37", "DCD7BA"),
        make("Editor Themes", "Synthwave", "262335", "34294F", "FF7EDB"),
        make("Editor Themes", "Cobalt", "193549", "1F4662", "FFC600"),
        make("Editor Themes", "Oceanic", "1B2B34", "343D46", "D8DEE9"),
        make("Editor Themes", "Horizon", "1C1E26", "2E303E", "FAB795"),
        make("Editor Themes", "GitHub Light", "FFFFFF", "F6F8FA", "24292F", outline: "D0D7DE", [.outlineWidth: 0.5]),
        make("Editor Themes", "Zenburn", "3F3F3F", "4F4F4F", "DCDCCC"),
        make("Editor Themes", "Tomorrow Night", "1D1F21", "373B41", "C5C8C6"),

        make("Pastel", "Pastel Pink", "FFE4EC", "FFC2D4", "7A2E4A"),
        make("Pastel", "Pastel Blue", "E3F2FD", "BBDEFB", "1A3A5C"),
        make("Pastel", "Pastel Mint", "E0F7EF", "B8EBD8", "1F5A45"),
        make("Pastel", "Pastel Lilac", "F1E6FF", "DCC6FF", "4A2E7A"),
        make("Pastel", "Peach", "FFE8D6", "FFCDB2", "6B3A2A"),
        make("Pastel", "Butter", "FFF6CC", "FFE799", "5C4A00"),

        make("Neon", "Neon Green", "050505", "0F0F0F", "39FF14", outline: "39FF14", [.outlineWidth: 1]),
        make("Neon", "Neon Pink", "050505", "0F0F0F", "FF10F0", outline: "FF10F0", [.outlineWidth: 1]),
        make("Neon", "Neon Blue", "050505", "0F0F0F", "00E5FF", outline: "00E5FF", [.outlineWidth: 1]),
        make("Neon", "Neon Orange", "050505", "0F0F0F", "FF6A00", outline: "FF6A00", [.outlineWidth: 1]),
        make("Neon", "Vaporwave", "2D1B4E", "B967FF", "FFFB96"),
        make("Neon", "Laser", "0A0014", "1E0038", "F9F871", outline: "9D4EDD", [.outlineWidth: 1]),

        make("Jewel Tones", "Crimson", "1A0508", "8B0A1A", "FFE5E8"),
        make("Jewel Tones", "Royal Blue", "08122B", "1E3A8A", "E0E7FF"),
        make("Jewel Tones", "Emerald", "02150E", "047857", "D1FAE5"),
        make("Jewel Tones", "Amber", "1F1300", "B45309", "FFF7E0"),
        make("Jewel Tones", "Violet", "12061F", "6D28D9", "EDE9FE"),
        make("Jewel Tones", "Teal", "021A1A", "0F766E", "CCFBF1"),
        make("Jewel Tones", "Coffee", "1E1410", "5C4033", "F3E5D8"),
        make("Jewel Tones", "Sand", "E8DCC4", "D2B48C", "3E2F1C"),
        make("Jewel Tones", "Steel", "2A3038", "4A5560", "E6EBF0"),
        make("Jewel Tones", "Wine", "1C0A12", "5E1B34", "F8E1EA"),

        make("Shapes", "Round Keys", nil, nil, nil, [.cornerRadius: 26, .keyGap: 6]),
        make("Shapes", "Square Keys", nil, nil, nil, [.cornerRadius: 0]),
        make("Shapes", "Outline Only", "000000", "FFFFFF", "FFFFFF", outline: "FFFFFF",
             [.keyOpacity: 0.05, .backgroundStrength: 0.5, .outlineWidth: 1]),
        make("Shapes", "Blue Outline", "111111", "1C1C1E", "FFFFFF", outline: "0A84FF", [.outlineWidth: 2]),

        make("Sizes", "Compact", nil, nil, nil, [.keyHeight: 36, .keyGap: 3, .rowGap: 4, .letterSize: 21, .capsSize: 21]),
        make("Sizes", "Large Keys", nil, nil, nil, [.keyHeight: 54, .letterSize: 29, .capsSize: 29]),
        make("Sizes", "Tall and Tight", nil, nil, nil, [.keyHeight: 50, .keyGap: 2, .rowGap: 3]),
    ]
}
