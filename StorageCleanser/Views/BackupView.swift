import SwiftUI
import UniformTypeIdentifiers

/// A three-step guide: plug in a drive, copy everything, then clear the phone.
struct BackupView: View {
    enum Scope: String, CaseIterable, Identifiable {
        case videos = "Videos only"
        case everything = "All photos and videos"
        var id: String { rawValue }
    }

    @EnvironmentObject private var library: PhotoLibrary
    @StateObject private var backup = BackupManager()
    @State private var scope: Scope = .everything
    @State private var showPicker = false
    @State private var isDeleting = false
    @State private var didDelete = false

    private var items: [MediaItem] {
        switch scope {
        case .everything: return library.allItems
        case .videos: return library.allItems.filter { $0.asset.mediaType == .video }
        }
    }
    private var itemBytes: Int64 { items.reduce(0) { $0 + $1.bytes } }
    private var backedUpBytes: Int64 { backup.backedUp.reduce(0) { $0 + $1.bytes } }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                switch backup.phase {
                case .intro: intro
                case .running: running
                case .finished: finished
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Move to a Drive")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(backup.phase == .running)
        .fileImporter(isPresented: $showPicker, allowedContentTypes: [.folder]) { result in
            if case .success(let folder) = result {
                didDelete = false
                backup.start(items: items, to: folder)
            }
        }
    }

    // MARK: - Step 1

    private var intro: some View {
        Group {
            Card {
                VStack(alignment: .leading, spacing: 18) {
                    Text("How it works")
                        .font(.title2.bold())
                    step(1, "Plug a USB drive into your iPhone", "Use the charging port. A memory stick or portable hard drive both work.")
                    step(2, "Tap the button below and pick your drive", "It appears in the list under Locations.")
                    step(3, "Wait while we copy", "Keep this app open and the drive plugged in. We check every file arrived safely.")
                    step(4, "Clear them off your iPhone", "Only after the copy is finished, and only if you say yes.")
                }
            }

            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Text("What should we copy?")
                        .font(.headline)
                    Picker("What to copy", selection: $scope) {
                        ForEach(Scope.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Text("\(items.count) items · about \(itemBytes.asStorage). Make sure your drive has at least this much room.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Button("Choose My Drive") { showPicker = true }
                .buttonStyle(BigButtonStyle())
                .disabled(items.isEmpty)
        }
    }

    private func step(_ number: Int, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.headline)
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Color.accentColor, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Step 2

    private var running: some View {
        Group {
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Copying to \(backup.folderName)…")
                        .font(.title2.bold())
                    ProgressView(value: backup.fraction)
                    Text("\(backup.done) of \(backup.total) · \(backup.bytesCopied.asStorage) copied")
                        .foregroundStyle(.secondary)
                    Label("Keep this app open and don't unplug the drive.", systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                }
            }
            Button("Stop") { backup.stop() }
                .buttonStyle(BigButtonStyle(color: .gray))
        }
    }

    // MARK: - Step 3

    private var finished: some View {
        Group {
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    if backup.interrupted {
                        Label("The drive was disconnected", systemImage: "exclamationmark.triangle.fill")
                            .font(.title3.bold())
                            .foregroundStyle(.orange)
                        Text("Plug it back in and start again. We'll skip the ones already copied.")
                            .foregroundStyle(.secondary)
                    } else {
                        Label("Copy finished", systemImage: "checkmark.circle.fill")
                            .font(.title3.bold())
                            .foregroundStyle(.green)
                    }
                    Text("\(backup.backedUp.count) items (\(backup.bytesCopied.asStorage)) are safely on \(backup.folderName), in a folder called “\(BackupManager.folderTitle)”.")
                    if backup.failedCount > 0 {
                        Text("\(backup.failedCount) couldn't be copied. They are still on your iPhone and won't be removed.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if didDelete {
                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Removed from your iPhone", systemImage: "sparkles")
                            .font(.headline)
                        RecentlyDeletedNote()
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            } else if !backup.backedUp.isEmpty {
                Card {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Clear them off your iPhone?")
                            .font(.headline)
                        Text("This frees about \(backedUpBytes.asStorage). Only the items that were copied are removed. If you use iCloud Photos, they are removed from iCloud too, so your drive becomes the only copy. Keep it somewhere safe.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Button {
                            Task {
                                isDeleting = true
                                didDelete = await library.delete(backup.backedUp)
                                isDeleting = false
                            }
                        } label: {
                            if isDeleting { ProgressView().tint(.white) } else { Text("Remove from iPhone") }
                        }
                        .buttonStyle(BigButtonStyle(color: .red))
                        .disabled(isDeleting)
                    }
                }
            }

            Button(backup.interrupted ? "Try Again" : "Start Over") { backup.reset() }
                .buttonStyle(BigButtonStyle(color: .gray))
        }
    }
}
