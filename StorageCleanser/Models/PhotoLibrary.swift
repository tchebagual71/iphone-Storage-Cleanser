import Photos
import SwiftUI

/// One photo or video, with how much space it takes up.
struct MediaItem: Identifiable, Hashable {
    let asset: PHAsset
    let bytes: Int64
    var id: String { asset.localIdentifier }
}

/// The groups of things we suggest cleaning up, in the order shown on the home screen.
enum CleanupCategory: String, CaseIterable, Identifiable {
    case duplicates
    case largeVideos
    case screenshots
    case screenRecordings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .duplicates: return "Duplicates"
        case .largeVideos: return "Large Videos"
        case .screenshots: return "Screenshots"
        case .screenRecordings: return "Screen Recordings"
        }
    }

    var explanation: String {
        switch self {
        case .duplicates: return "Exact extra copies. We keep one of each for you."
        case .largeVideos: return "Videos take the most space. Biggest first."
        case .screenshots: return "Old screenshots you probably don't need anymore."
        case .screenRecordings: return "Recordings of your screen."
        }
    }

    var icon: String {
        switch self {
        case .duplicates: return "square.on.square"
        case .largeVideos: return "video.fill"
        case .screenshots: return "camera.viewfinder"
        case .screenRecordings: return "record.circle"
        }
    }

    var tint: Color {
        switch self {
        case .duplicates: return .orange
        case .largeVideos: return .purple
        case .screenshots: return .blue
        case .screenRecordings: return .red
        }
    }

    /// Duplicates are safe to remove, so they start out ticked.
    var startsSelected: Bool { self == .duplicates }
}

struct DeviceStorage {
    var total: Int64 = 0
    var free: Int64 = 0
    var used: Int64 { max(total - free, 0) }
    var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }

    static func current() -> DeviceStorage {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        let values = try? url.resourceValues(forKeys: [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
        ])
        return DeviceStorage(
            total: Int64(values?.volumeTotalCapacity ?? 0),
            free: values?.volumeAvailableCapacityForImportantUsage ?? 0
        )
    }
}

private struct ScanResult: @unchecked Sendable {
    var all: [MediaItem] = []
    var groups: [CleanupCategory: [MediaItem]] = [:]
}

@MainActor
final class PhotoLibrary: ObservableObject {
    static let largeVideoThreshold: Int64 = 50 * 1024 * 1024

    @Published var authorization = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @Published var isScanning = false
    @Published var hasScanned = false
    @Published var progress: Double = 0
    @Published var allItems: [MediaItem] = []
    @Published var groups: [CleanupCategory: [MediaItem]] = [:]
    @Published var storage = DeviceStorage.current()

    var hasAccess: Bool { authorization == .authorized || authorization == .limited }
    var totalBytes: Int64 { allItems.reduce(0) { $0 + $1.bytes } }

    func items(in category: CleanupCategory) -> [MediaItem] { groups[category] ?? [] }
    func bytes(in category: CleanupCategory) -> Int64 { items(in: category).reduce(0) { $0 + $1.bytes } }

    func requestAccess() async {
        authorization = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        if hasAccess { await scan() }
    }

    func scan() async {
        guard hasAccess, !isScanning else { return }
        isScanning = true
        progress = 0
        let result = await Task.detached(priority: .userInitiated) { [weak self] in
            Self.performScan { value in
                Task { @MainActor in self?.progress = value }
            }
        }.value
        allItems = result.all
        groups = result.groups
        storage = .current()
        isScanning = false
        hasScanned = true
    }

    /// Asks iOS to delete the items. iOS shows its own confirmation.
    /// Returns true if they were deleted, false if the person said no.
    func delete(_ items: [MediaItem]) async -> Bool {
        guard !items.isEmpty else { return false }
        let assets = items.map(\.asset) as NSArray
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(assets)
            }
        } catch {
            return false
        }
        let gone = Set(items.map(\.id))
        allItems.removeAll { gone.contains($0.id) }
        for key in groups.keys {
            groups[key]?.removeAll { gone.contains($0.id) }
        }
        storage = .current()
        return true
    }

    // MARK: - Scanning

    nonisolated private static func performScan(progress: @escaping @Sendable (Double) -> Void) -> ScanResult {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let fetch = PHAsset.fetchAssets(with: options)
        let count = fetch.count
        var result = ScanResult()
        result.all.reserveCapacity(count)

        var screenshots: [MediaItem] = []
        var recordings: [MediaItem] = []
        var largeVideos: [MediaItem] = []
        var byFingerprint: [String: [MediaItem]] = [:]

        fetch.enumerateObjects { asset, index, _ in
            let resources = PHAssetResource.assetResources(for: asset)
            let bytes = resources.reduce(Int64(0)) { sum, resource in
                sum + ((resource.value(forKey: "fileSize") as? NSNumber)?.int64Value ?? 0)
            }
            let item = MediaItem(asset: asset, bytes: bytes)
            result.all.append(item)

            let isRecording = asset.mediaType == .video
                && resources.contains { $0.originalFilename.hasPrefix("RPReplay") }

            if asset.mediaSubtypes.contains(.photoScreenshot) {
                screenshots.append(item)
            } else if isRecording {
                recordings.append(item)
            } else if asset.mediaType == .video, bytes >= largeVideoThreshold {
                largeVideos.append(item)
            }

            // Two items are treated as the same only when everything matches:
            // kind, dimensions, the second they were taken, length and file size.
            if bytes > 0, let date = asset.creationDate {
                let key = "\(asset.mediaType.rawValue)|\(asset.pixelWidth)x\(asset.pixelHeight)|"
                    + "\(Int(date.timeIntervalSince1970))|\(Int(asset.duration * 100))|\(bytes)"
                byFingerprint[key, default: []].append(item)
            }

            if index % 200 == 0, count > 0 {
                progress(Double(index) / Double(count))
            }
        }

        // Keep one of each set (a favourite if there is one) and offer the rest.
        var duplicates: [MediaItem] = []
        for group in byFingerprint.values where group.count > 1 {
            let keeper = group.first { $0.asset.isFavorite } ?? group[0]
            duplicates.append(contentsOf: group.filter { $0.id != keeper.id })
        }

        let bySize: (MediaItem, MediaItem) -> Bool = { $0.bytes > $1.bytes }
        result.groups = [
            .duplicates: duplicates.sorted(by: bySize),
            .largeVideos: largeVideos.sorted(by: bySize),
            .screenshots: screenshots,
            .screenRecordings: recordings.sorted(by: bySize),
        ]
        progress(1)
        return result
    }
}
