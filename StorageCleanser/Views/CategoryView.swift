import Photos
import SwiftUI

/// Shows everything in one clean-up group. Tap to tick, then delete what's ticked.
struct CategoryView: View {
    let category: CleanupCategory

    @EnvironmentObject private var library: PhotoLibrary
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<String> = []
    @State private var didPreselect = false
    @State private var isDeleting = false
    @State private var showDeletedNote = false
    @State private var freed: Int64 = 0

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 3), count: 3)

    private var items: [MediaItem] { library.items(in: category) }
    private var chosen: [MediaItem] { items.filter { selected.contains($0.id) } }
    private var chosenBytes: Int64 { chosen.reduce(0) { $0 + $1.bytes } }
    private var allSelected: Bool { !items.isEmpty && selected.count >= items.count }

    var body: some View {
        ScrollView {
            Text(category.explanation + " Tap the ones you want to remove.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal)

            LazyVGrid(columns: columns, spacing: 3) {
                ForEach(items) { item in
                    tile(item)
                }
            }
        }
        .navigationTitle(category.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button(allSelected ? "Select None" : "Select All") {
                selected = allSelected ? [] : Set(items.map(\.id))
            }
        }
        .safeAreaInset(edge: .bottom) { deleteBar }
        .onAppear {
            if !didPreselect, category.startsSelected {
                selected = Set(items.map(\.id))
            }
            didPreselect = true
        }
        .alert("Removed! \(freed.asStorage) on its way back", isPresented: $showDeletedNote) {
            Button("OK") {
                if items.isEmpty { dismiss() }
            }
        } message: {
            RecentlyDeletedNote()
        }
    }

    private func tile(_ item: MediaItem) -> some View {
        let isOn = selected.contains(item.id)
        return Thumbnail(asset: item.asset)
            .overlay(alignment: .bottomLeading) {
                Text(item.bytes.asStorage)
                    .font(.caption2.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(.black.opacity(0.55), in: Capsule())
                    .padding(4)
            }
            .overlay(alignment: .topTrailing) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(.white, isOn ? Color.accentColor : .black.opacity(0.25))
                    .padding(5)
            }
            .overlay {
                if isOn { Color.accentColor.opacity(0.2) }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if isOn { selected.remove(item.id) } else { selected.insert(item.id) }
            }
            .accessibilityLabel(item.asset.mediaType == .video ? "Video" : "Photo")
            .accessibilityValue(isOn ? "Selected" : "Not selected")
            .accessibilityAddTraits(.isButton)
    }

    private var deleteBar: some View {
        Button {
            Task { await deleteChosen() }
        } label: {
            if isDeleting {
                ProgressView().tint(.white)
            } else if chosen.isEmpty {
                Text("Tap items to select them")
            } else {
                Text("Remove \(chosen.count) · Free \(chosenBytes.asStorage)")
            }
        }
        .buttonStyle(BigButtonStyle(color: chosen.isEmpty ? .gray : .red))
        .disabled(chosen.isEmpty || isDeleting)
        .padding()
        .background(.bar)
    }

    private func deleteChosen() async {
        let toDelete = chosen
        let bytes = chosenBytes
        isDeleting = true
        let deleted = await library.delete(toDelete)
        isDeleting = false
        if deleted {
            selected = []
            freed = bytes
            showDeletedNote = true
        }
    }
}
