// Custom KB. Author: Kamal Ahmed.
import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var model: HistoryModel
    @Environment(\.dismiss) private var dismiss

    private let sizeChoices = [50, 100, 200, 500, 1000, 2000]

    @State private var fixedEmoji = ""


    private var maxItems: Binding<Int> {
        Binding(get: { model.history.maxItems }, set: { model.setMaxItems($0) })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Keep", selection: maxItems) {
                        ForEach(sizeChoices, id: \.self) { Text("\($0) clips").tag($0) }
                    }
                    Toggle("Log clipboard when app opens", isOn: $model.captureOnOpen)
                } header: {
                    Text("History")
                } footer: {
                    Text("Pinned clips are never removed. \(model.history.items.count) stored now.")
                }

                Section {
                    NavigationLink("Features") {
                        List {
                            Section {
                                ForEach(Authorship.features, id: \.title) { feature in
                                    Label {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(feature.title).font(.headline)
                                            Text(feature.detail).font(.subheadline).foregroundStyle(.secondary)
                                        }
                                    } icon: {
                                        Image(systemName: feature.symbol)
                                    }
                                    .padding(.vertical, 2)
                                }
                            } footer: {
                                Text(Authorship.line)
                            }
                        }
                        .navigationTitle("\(Authorship.appName) Features")
                        .navigationBarTitleDisplayMode(.inline)
                    }
                }

                Section {
                    NavigationLink("Keyboard Look") {
                        KeyboardLookView(directory: model.location.directory, isShared: model.location.isShared)
                    }
                } footer: {
                    Text("Key sizes, spacing, positions and colours, with a live preview. The same sliders are in the keyboard's ⋯ menu under Adjust Sizes and Colours.")
                }

                Section {
                    TextField("Type your emoji here", text: $fixedEmoji)
                        .onChange(of: fixedEmoji) { text in
                            EmojiPins.save(EmojiPins.parse(text), to: model.location.directory)
                        }
                        .onAppear {
                            fixedEmoji = EmojiPins.load(from: model.location.directory).joined()
                        }
                } header: {
                    Text("Fixed emoji")
                } footer: {
                    if model.location.isShared {
                        Text("The keyboard's emoji bar shows exactly these, in this order. To see recently used emoji after them, turn on Recent Emoji in the keyboard's ⋯ menu under Keyboard. In the keyboard you can also touch and hold any emoji to pin or unpin it.")
                    } else {
                        Text("The app and keyboard are not sharing storage on this install, so set fixed emoji in the keyboard instead: touch and hold any emoji in the emoji bar and choose Pin.")
                    }
                }

                Section {
                    SetupSteps()
                    Button("Open Settings") { openSystemSettings() }
                } header: {
                    Text("Keyboard setup")
                }

                Section {
                    LabeledContent("App and keyboard share one log", value: model.location.isShared ? "Yes" : "No")
                } header: {
                    Text("Status")
                } footer: {
                    if model.location.isShared {
                        Text("Clips logged in either place show up in both.")
                    } else {
                        Text("Your installer did not give Custom KB a shared App Group, so the keyboard keeps its own log and this app keeps another. The keyboard still logs and pastes normally. Reinstalling with App Groups kept enabled in the installer fixes this.")
                    }
                }

                Section {
                    Text("iOS only lets an app read the clipboard while that app, or its keyboard, is on screen. Custom KB cannot log copies in the background, and it cannot change Apple's keyboard. Text and links are logged; images are not.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("Tip: Shortcuts › Open App › Custom KB, assigned to Back Tap, logs the current clipboard with a double tap.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("What it can't do")
                }

                Section("About") {
                    LabeledContent("Author", value: Authorship.author)
                    LabeledContent("Credits", value: Authorship.credits)
                    if let url = URL(string: Authorship.repository) {
                        Link("Source Code", destination: url)
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
