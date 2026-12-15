// Custom KB. Author: Kamal Ahmed.
import SwiftUI
import UIKit

/// The real keyboard keys, drawn inside the app so changes show as they are made.
private struct KeyboardPreview: UIViewRepresentable {
    let style: KeyboardStyle
    let arabic: Bool

    func makeUIView(context: Context) -> TypingView {
        let view = TypingView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: TypingView, context: Context) {
        view.style = style
        view.arabic = arabic
    }
}

/// The whole-keyboard RGB lighting, shown behind the preview.
private struct LightingPreview: UIViewRepresentable {
    let style: KeyboardStyle

    func makeUIView(context: Context) -> LightingBackdrop {
        LightingBackdrop()
    }

    func updateUIView(_ view: LightingBackdrop, context: Context) {
        view.style = style
    }
}

/// Sliders and colour pickers for the keyboard's sizes and colours.
/// The keyboard reads the same file, so it picks the changes up the next time it opens.
struct KeyboardLookView: View {
    let directory: URL
    let isShared: Bool

    @State private var style = KeyboardStyle()
    @State private var arabic = false

    private var previewHeight: CGFloat {
        CGFloat((style[.keyHeight] + style[.rowGap]) * (4 + Double(TypingView.numberRowWeight)))
    }

    private var previewBackground: Color {
        let strength = style[.backgroundStrength]
        if let hex = style[.background], let custom = UIColor(hex: hex) {
            return Color(custom).opacity(strength)
        }
        return Color.black.opacity(strength)
    }

    var body: some View {
        VStack(spacing: 0) {
            // The preview stays put while the settings scroll underneath it.
            KeyboardPreview(style: style, arabic: arabic)
                .frame(height: previewHeight)
                .padding(.top, 6)
                .background(
                    ZStack {
                        Color(white: 0.17)
                        previewBackground
                        LightingPreview(style: style)
                    }
                )
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .environment(\.colorScheme, .dark)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            Form {
                Section {
                    ForEach(KeyboardPreset.categories, id: \.self) { category in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(category)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.secondary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 12) {
                                    ForEach(KeyboardPreset.all.filter { $0.category == category }) { preset in
                                        Button {
                                            preset.apply(to: &style)
                                            save()
                                        } label: {
                                            VStack(spacing: 4) {
                                                Image(uiImage: PresetPhoto.image(for: preset, base: style, width: 230))
                                                Text(preset.name)
                                                    .font(.caption)
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                            }
                                            .frame(width: 230)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                    Toggle("Preview Arabic", isOn: $arabic)
                } header: {
                    Text("Presets")
                } footer: {
                    if isShared {
                        Text("\(KeyboardPreset.all.count) presets. A colour preset keeps your own key and letter sizes.")
                    } else {
                        Text("The app and keyboard are not sharing storage on this install, so changes made here will not reach the keyboard. Use Adjust Sizes and Colours in the keyboard's ⋯ menu instead.")
                    }
                }

                Section {
                    TextField("Up to four characters", text: Binding(
                        get: { style.bottomKeys },
                        set: {
                            style.bottomKeys = $0
                            save()
                        }
                    ))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                } header: {
                    Text("Bottom row keys")
                } footer: {
                    Text("Extra keys beside the space bar, such as @ ? and a full stop. Type any characters you want, or clear the field to remove them.")
                }

                Section("Lighting and layout") {
                    Picker("RGB Lighting", selection: Binding(
                        get: { style.lighting },
                        set: {
                            style.lighting = $0
                            save()
                        }
                    )) {
                        ForEach(KeyboardStyle.Lighting.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("RGB Covers", selection: Binding(
                        get: { style.lightingCover },
                        set: {
                            style.lightingCover = $0
                            save()
                        }
                    )) {
                        ForEach(KeyboardStyle.LightingCover.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("Split Keyboard", selection: Binding(
                        get: { style.split },
                        set: {
                            style.split = $0
                            save()
                        }
                    )) {
                        ForEach(KeyboardStyle.Split.allCases) { Text($0.title).tag($0) }
                    }
                }

                Section("Sizes and positions") {
                    ForEach(KeyboardStyle.Metric.allCases) { metric in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(metric.title)
                                Spacer()
                                Text(label(for: metric))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            Slider(value: binding(for: metric), in: metric.range, step: metric.step)
                        }
                    }
                }

                Section("Colours") {
                    ForEach(KeyboardStyle.Paint.allCases) { paint in
                        HStack {
                            ColorPicker(paint.title, selection: binding(for: paint), supportsOpacity: false)
                            if style[paint] != nil {
                                Button("Standard") {
                                    style[paint] = nil
                                    save()
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                }

                Section {
                    Button("Reset Everything", role: .destructive) {
                        style = KeyboardStyle()
                        save()
                    }
                }
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Keyboard Look")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { style = KeyboardStyle.load(from: directory) }
    }

    private func label(for metric: KeyboardStyle.Metric) -> String {
        let value = style[metric]
        return metric.isFraction ? "\(Int((value * 100).rounded()))%" : String(format: "%g pt", value)
    }

    private func binding(for metric: KeyboardStyle.Metric) -> Binding<Double> {
        Binding(
            get: { style[metric] },
            set: {
                style[metric] = $0
                save()
            }
        )
    }

    private func binding(for paint: KeyboardStyle.Paint) -> Binding<Color> {
        Binding(
            get: { Color(style[paint].flatMap { UIColor(hex: $0) } ?? .gray) },
            set: {
                style[paint] = UIColor($0).hexString
                save()
            }
        )
    }

    private func save() {
        PresetPhoto.reset()   // every picture includes the user's own sizes
        style.save(to: directory)
    }
}
