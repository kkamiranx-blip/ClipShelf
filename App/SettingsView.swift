import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: HistoryModel
    @Environment(\.dismiss) private var dismiss

    private let sizeChoices = [50, 100, 200, 500, 1000, 2000]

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
