// Custom KB. Author: Kamal Ahmed.
import SwiftUI
import UIKit

struct HistoryView: View {
    @EnvironmentObject private var model: HistoryModel
    @State private var query = ""
    @State private var editing: ClipItem?
    @State private var showSettings = false
    @State private var confirmClear = false
    @State private var tab: HistoryTab = .all

    private enum HistoryTab: String, CaseIterable, Identifiable {
        case all = "All"
        case favorites = "Favorites"
        case snippets = "Snippets"
        var id: String { rawValue }
    }

    /// Searched once per change, not once per redraw.
    @State private var results: [ClipItem] = []

    var body: some View {
        NavigationStack {
            Group {
                if model.history.items.isEmpty {
                    emptyState
                } else {
                    list
                }
            }
            .navigationTitle(model.history.items.isEmpty ? "Custom KB" : "Custom KB · \(model.history.items.count)")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showSettings = true
                    } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .destructive) {
                        confirmClear = true
                    } label: {
                        Label("Clear", systemImage: "trash")
                    }
                    .disabled(model.history.recentItems.isEmpty)
                }
            }
            .searchable(text: $query, prompt: "Search clips")
            .confirmationDialog("Delete every unpinned clip?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Delete Unpinned", role: .destructive) { model.clearUnpinned() }
                Button("Cancel", role: .cancel) {}
            }
            .sheet(item: $editing) { item in
                EditClipView(item: item)
                    .environmentObject(model)
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
                    .environmentObject(model)
            }
            .overlay(alignment: .bottom) { toastView }
            .safeAreaInset(edge: .bottom) {
                Text(Authorship.line)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(.bar)
            }
            .onAppear {
                model.refresh()
                results = model.history.search(query)
            }
            .onChange(of: query) { _, new in results = model.history.search(new) }
            .onChange(of: model.history.items) { _, _ in results = model.history.search(query) }
        }
    }

    private var list: some View {
        let shown: [ClipItem]
        switch tab {
        case .all: shown = results
        case .favorites: shown = results.filter { $0.pinned }
        case .snippets: shown = results.filter { $0.isSnippet }
        }
        return List {
            let pinned = shown.filter { $0.pinned }
            let recent = shown.filter { !$0.pinned }
            if !pinned.isEmpty {
                Section("Pinned") {
                    ForEach(pinned) { row(for: $0) }
                }
            }
            if !recent.isEmpty {
                Section(pinned.isEmpty ? "" : "Recent") {
                    ForEach(recent) { row(for: $0) }
                }
            }
            if shown.isEmpty {
                Text(query.isEmpty ? emptyText : "No clips match “\(query)”.")
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.insetGrouped)
        .safeAreaInset(edge: .top) {
            Picker("Show", selection: $tab) {
                ForEach(HistoryTab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 6)
            .background(.bar)
        }
    }

    private var emptyText: String {
        switch tab {
        case .all: return "Nothing logged yet."
        case .favorites: return "No favourites yet."
        case .snippets: return "No snippets yet. Swipe a clip and tap Snippet."
        }
    }

    private func row(for item: ClipItem) -> some View {
        Button {
            model.copy(item)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.text.trimmingCharacters(in: .whitespacesAndNewlines))
                    .lineLimit(3)
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 6) {
                    if item.pinned {
                        Image(systemName: "pin.fill").foregroundStyle(.orange)
                    }
                    Text(item.looksLikeURL ? "Link" : "Text")
                    Text("·")
                    Text(item.createdAt, format: .dateTime.month().day().hour().minute())
                    Text("· \(item.text.count) chars")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button {
                model.toggleSnippet(item)
            } label: {
                Label(item.isSnippet ? "Unsnippet" : "Snippet", systemImage: "text.badge.star")
            }
            .tint(.indigo)
            Button(role: .destructive) {
                model.delete(item)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                model.togglePin(item)
            } label: {
                Label(item.pinned ? "Unpin" : "Pin", systemImage: item.pinned ? "pin.slash" : "pin")
            }
            .tint(.orange)
        }
        .contextMenu {
            Button { model.copy(item) } label: { Label("Copy", systemImage: "doc.on.doc") }
            Button { editing = item } label: { Label("Edit", systemImage: "pencil") }
            Button { model.togglePin(item) } label: {
                Label(item.pinned ? "Unpin" : "Pin", systemImage: item.pinned ? "pin.slash" : "pin")
            }
            ShareLink(item: item.text)
            Button(role: .destructive) { model.delete(item) } label: { Label("Delete", systemImage: "trash") }
        }
    }

    private var emptyState: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Image(systemName: "doc.on.clipboard")
                    .font(.system(size: 44))
                    .foregroundStyle(.secondary)
                Text("Nothing logged yet")
                    .font(.title2.bold())
                Text("Custom KB logs what you copy whenever its keyboard or this app is open. Set the keyboard up once:")
                    .foregroundStyle(.secondary)
                SetupSteps()
                Button("Open Settings") { openSystemSettings() }
                    .buttonStyle(.borderedProminent)
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var toastView: some View {
        if let message = model.toast {
            Text(message)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.thinMaterial, in: Capsule())
                .padding(.bottom, 24)
                .transition(.opacity)
                .task(id: message) {
                    try? await Task.sleep(nanoseconds: 1_400_000_000)
                    if model.toast == message {
                        model.toast = nil
                    }
                }
        }
    }
}

struct SetupSteps: View {
    private let steps = [
        "Settings › General › Keyboard › Keyboards › Add New Keyboard › Custom KB.",
        "Tap Custom KB in that list and turn on Allow Full Access. iOS requires it before a keyboard may read the clipboard. Custom KB has no network code; the log stays on this iPhone.",
        "Settings › Custom KB › Paste from Other Apps › Allow, so opening this app can log without asking each time.",
        "In any app, hold the globe key and choose Custom KB. Tap a clip to type it in.",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(index + 1).").bold().monospacedDigit()
                    Text(step)
                }
                .font(.callout)
            }
        }
    }
}

struct EditClipView: View {
    @EnvironmentObject private var model: HistoryModel
    @Environment(\.dismiss) private var dismiss
    let item: ClipItem
    @State private var text: String

    init(item: ClipItem) {
        self.item = item
        _text = State(initialValue: item.text)
    }

    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .padding(.horizontal, 12)
                .navigationTitle("Edit Clip")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            model.update(item, text: text)
                            dismiss()
                        }
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
        }
    }
}

@MainActor
func openSystemSettings() {
    if let url = URL(string: UIApplication.openSettingsURLString) {
        UIApplication.shared.open(url)
    }
}
