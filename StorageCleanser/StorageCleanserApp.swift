import SwiftUI

@main
struct StorageCleanserApp: App {
    @StateObject private var library = PhotoLibrary()

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environmentObject(library)
        }
    }
}

extension Int64 {
    /// "1.2 GB", "340 MB" – the same style the Settings app uses.
    var asStorage: String {
        formatted(.byteCount(style: .file))
    }
}
