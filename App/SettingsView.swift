import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var model: HistoryModel
    @Environment(\.dismiss) private var dismiss

    private let sizeChoices = [50, 100, 200, 500, 1000, 2000]

    @State private var copiedDiagnostics = false
    @State private var selfTestResults: [SelfTest.Result] = []
    @State private var footprint: String?
    @State private var fixedEmoji = ""

    /// Collected once when the section appears, not on every redraw.
    @State private var diagnostics: [Diagnostics.Row] = []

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
                        Text("These always come first in the keyboard's emoji bar, in this order. In the keyboard you can also touch and hold any emoji to pin or unpin it.")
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
                        Text("Your installer did not give ClipShelf a shared App Group, so the keyboard keeps its own log and this app keeps another. The keyboard still logs and pastes normally. Reinstalling with App Groups kept enabled in the installer fixes this.")
                    }
                }

                Section {
                    ForEach(diagnostics) { row in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.label)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(row.value)
                                .font(.callout)
                                .textSelection(.enabled)
                        }
                    }
                    Button(copiedDiagnostics ? "Copied" : "Copy diagnostics") {
                        UIPasteboard.general.string = Diagnostics.text(diagnostics)
                        copiedDiagnostics = true
                    }
                } header: {
                    Text("Diagnostics")
                } footer: {
                    Text("If the keyboard is missing from iOS Settings, send a screenshot of this section.")
                }
                .onAppear { diagnostics = Diagnostics.collect(location: model.location) }

                Section {
                    HStack {
                        Text("Memory in use now")
                        Spacer()
                        Text(footprint ?? "unavailable")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Button("Run on-device tests") {
                        selfTestResults = SelfTest.runAll()
                        footprint = MemoryProbe.footprintText()
                    }
                    ForEach(selfTestResults) { result in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(result.passed ? "PASS" : "FAIL")  \(result.name)")
                                .font(.callout)
                                .foregroundStyle(result.passed ? Color.green : Color.red)
                            Text(result.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("On-device tests")
                } footer: {
                    Text("Runs the core log checks on this phone against a temporary store, not your history. Send a screenshot of the results.")
                }

                Section {
                    Text("iOS only lets an app read the clipboard while that app, or its keyboard, is on screen. ClipShelf cannot log copies in the background, and it cannot change Apple's keyboard. Text and links are logged; images are not.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("Tip: Shortcuts › Open App › ClipShelf, assigned to Back Tap, logs the current clipboard with a double tap.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("What it can't do")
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
