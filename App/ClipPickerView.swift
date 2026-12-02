import SwiftUI

/// Opened from Control Center. Choosing a clip copies it; then switch back to
/// the app you were in and paste.
struct ClipPickerView: View {
    @EnvironmentObject private var model: HistoryModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if model.history.items.isEmpty {
                    Text("Nothing copied yet.")
                        .foregroundStyle(.secondary)
                }
                // Favourites sort first, so they lead the list.
                ForEach(model.history.ordered) { item in
                    Button {
                        model.copy(item)
                        model.toast = "Copied. Switch back and paste."
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.text.trimmingCharacters(in: .whitespacesAndNewlines))
                                .lineLimit(2)
                                .foregroundStyle(.primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            HStack(spacing: 6) {
                                if item.pinned {
                                    Image(systemName: "star.fill").foregroundStyle(.yellow)
                                }
                                Text(item.createdAt, format: .dateTime.month().day().hour().minute())
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .navigationTitle("Choose a Clip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}
