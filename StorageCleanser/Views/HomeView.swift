import Photos
import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var library: PhotoLibrary
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    storageCard

                    switch library.authorization {
                    case .notDetermined:
                        welcomeCard
                    case .denied, .restricted:
                        deniedCard
                    default:
                        if library.isScanning || !library.hasScanned {
                            scanningCard
                        } else {
                            results
                        }
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Storage Cleanser")
            .navigationDestination(for: CleanupCategory.self) { CategoryView(category: $0) }
            .refreshable { await library.scan() }
            .task {
                if library.hasAccess, !library.hasScanned { await library.scan() }
            }
        }
    }

    // MARK: - Cards

    private var storageCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Text("Your iPhone")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("\(library.storage.free.asStorage) free")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                ProgressView(value: library.storage.usedFraction)
                    .tint(library.storage.usedFraction > 0.9 ? .red : .accentColor)
                Text("\(library.storage.used.asStorage) of \(library.storage.total.asStorage) used")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if library.hasScanned {
                    Text("Photos and videos: \(library.totalBytes.asStorage)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var welcomeCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                Text("Let's free up some space")
                    .font(.title2.bold())
                Text("We'll look through your photos and videos and show you what's taking up room. Nothing is deleted unless you say so.")
                    .foregroundStyle(.secondary)
                Button("Get Started") {
                    Task { await library.requestAccess() }
                }
                .buttonStyle(BigButtonStyle())
            }
        }
    }

    private var deniedCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                Text("We need to see your photos")
                    .font(.title2.bold())
                Text("Tap the button below, choose Photos, then choose Full Access. Come back here when you're done.")
                    .foregroundStyle(.secondary)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(BigButtonStyle())
            }
        }
    }

    private var scanningCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Text("Looking through your photos…")
                    .font(.headline)
                ProgressView(value: library.progress)
                Text("This can take a minute if you have a lot of them.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var results: some View {
        let found = CleanupCategory.allCases.filter { !library.items(in: $0).isEmpty }

        if library.authorization == .limited {
            Card {
                Text("You've only shared some of your photos, so we can only clean up those. To include everything, open Settings and choose Full Access.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }

        sectionTitle("Quick clean-up")
        if found.isEmpty {
            Card {
                Label("Nothing obvious to clean up. Nice!", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
        }
        ForEach(found) { category in
            NavigationLink(value: category) {
                row(
                    icon: category.icon,
                    tint: category.tint,
                    title: category.title,
                    detail: "\(library.items(in: category).count) items",
                    trailing: library.bytes(in: category).asStorage
                )
            }
            .buttonStyle(.plain)
        }

        sectionTitle("Free up even more")
        NavigationLink {
            BackupView()
        } label: {
            row(
                icon: "externaldrive.fill",
                tint: .green,
                title: "Move photos to a drive",
                detail: "Save them to a USB drive, then clear them off your iPhone",
                trailing: ""
            )
        }
        .buttonStyle(.plain)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.title3.bold())
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
    }

    private func row(icon: String, tint: Color, title: String, detail: String, trailing: String) -> some View {
        Card {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .background(tint, in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                Text(trailing)
                    .font(.headline)
                    .foregroundStyle(tint)
                Image(systemName: "chevron.right")
                    .font(.footnote.bold())
                    .foregroundStyle(.tertiary)
            }
        }
    }
}
