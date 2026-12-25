import Photos
import SwiftUI

/// Copies original photos and videos to a folder the person picked
/// (a plugged-in drive, or anywhere else the Files app can reach).
@MainActor
final class BackupManager: ObservableObject {
    enum Phase { case intro, running, finished }

    @Published var phase: Phase = .intro
    @Published var done = 0
    @Published var total = 0
    @Published var bytesCopied: Int64 = 0
    @Published var failedCount = 0
    /// True if the drive went away partway through.
    @Published var interrupted = false
    /// Only items whose files were copied and checked. These are the only ones we offer to remove.
    @Published var backedUp: [MediaItem] = []
    @Published var folderName = ""

    static let folderTitle = "iPhone Photos Backup"

    private var task: Task<Void, Never>?

    var fraction: Double { total > 0 ? Double(done) / Double(total) : 0 }

    func start(items: [MediaItem], to folder: URL) {
        phase = .running
        done = 0
        total = items.count
        bytesCopied = 0
        failedCount = 0
        interrupted = false
        backedUp = []
        folderName = folder.lastPathComponent

        task = Task {
            let scoped = folder.startAccessingSecurityScopedResource()
            UIApplication.shared.isIdleTimerDisabled = true
            defer {
                UIApplication.shared.isIdleTimerDisabled = false
                if scoped { folder.stopAccessingSecurityScopedResource() }
            }

            let root = folder.appendingPathComponent(Self.folderTitle, isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            } catch {
                interrupted = true
                phase = .finished
                return
            }

            for item in items {
                if Task.isCancelled { break }
                do {
                    let bytes = try await Self.export(item.asset, into: root)
                    backedUp.append(item)
                    bytesCopied += bytes
                } catch {
                    if !FileManager.default.fileExists(atPath: root.path) {
                        interrupted = true
                        break
                    }
                    failedCount += 1
                }
                done += 1
            }
            phase = .finished
        }
    }

    func stop() {
        task?.cancel()
    }

    func reset() {
        task?.cancel()
        phase = .intro
        backedUp = []
    }

    // MARK: - Copying one item

    private enum BackupError: Error { case nothingToCopy, verifyFailed }

    private static let wantedTypes: Set<PHAssetResourceType> = [
        .photo, .video, .pairedVideo, .audio, .alternatePhoto,
        .fullSizePhoto, .fullSizeVideo, .fullSizePairedVideo,
    ]
    private static let editedTypes: Set<PHAssetResourceType> = [
        .fullSizePhoto, .fullSizeVideo, .fullSizePairedVideo,
    ]

    /// Copies the original files (and the edited version, if any) into a year-month folder,
    /// checks every copy arrived whole, and returns the number of bytes now on the drive.
    nonisolated private static func export(_ asset: PHAsset, into root: URL) async throws -> Int64 {
        let resources = PHAssetResource.assetResources(for: asset).filter { wantedTypes.contains($0.type) }
        guard !resources.isEmpty else { throw BackupError.nothingToCopy }

        let fm = FileManager.default
        let dir = root.appendingPathComponent(monthFolder(for: asset.creationDate), isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let primary = resources.first { $0.type == .photo || $0.type == .video } ?? resources[0]
        let stem = (primary.originalFilename as NSString).deletingPathExtension
        let shortID = String(asset.localIdentifier.prefix(8))

        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true  // fetch the original from iCloud if it isn't on the phone

        var total: Int64 = 0
        for resource in resources {
            let ext = (resource.originalFilename as NSString).pathExtension
            let suffix = editedTypes.contains(resource.type) ? " (edited)" : ""
            func name(_ extra: String) -> String {
                stem + suffix + extra + (ext.isEmpty ? "" : "." + ext)
            }

            // Write to the phone first, then copy across, so a half-written file never
            // sits on the drive looking like a finished one.
            let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? fm.removeItem(at: temp) }
            try await PHAssetResourceManager.default().writeData(for: resource, toFile: temp, options: options)
            let size = fileSize(temp)
            guard size > 0 else { throw BackupError.verifyFailed }

            var destination = dir.appendingPathComponent(name(""))
            if fm.fileExists(atPath: destination.path) {
                if fileSize(destination) == size { total += size; continue }  // already backed up
                destination = dir.appendingPathComponent(name("-" + shortID))
                if fm.fileExists(atPath: destination.path) {
                    if fileSize(destination) == size { total += size; continue }
                    try fm.removeItem(at: destination)
                }
            }

            try fm.copyItem(at: temp, to: destination)
            guard fileSize(destination) == size else {
                try? fm.removeItem(at: destination)
                throw BackupError.verifyFailed
            }
            total += size
        }
        return total
    }

    nonisolated private static func fileSize(_ url: URL) -> Int64 {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes?[.size] as? NSNumber)?.int64Value ?? -1
    }

    nonisolated private static func monthFolder(for date: Date?) -> String {
        guard let date else { return "Unknown date" }
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
    }
}
