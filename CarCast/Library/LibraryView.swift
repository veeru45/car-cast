import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject private var library: VideoLibrary
    @StateObject private var playback = PlaybackManager.shared
    @State private var showingPhotosPicker = false
    @State private var showingFilesPicker = false
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var selectedItem: VideoItem?
    @State private var thumbnails: [UUID: UIImage] = [:]

    var body: some View {
        NavigationStack {
            Group {
                if library.items.isEmpty {
                    emptyState
                } else {
                    List {
                        ForEach(library.items) { item in
                            Button { selectedItem = item } label: {
                                HStack(spacing: 12) {
                                    thumbnail(for: item)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .lineLimit(2)
                                        Text("Saved on this iPhone")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "play.circle.fill")
                                        .font(.title2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .swipeActions {
                                Button(role: .destructive) {
                                    library.remove(item)
                                } label: { Label("Delete", systemImage: "trash") }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { showingPhotosPicker = true } label: {
                            Label("Import from Photos", systemImage: "photo")
                        }
                        Button { showingFilesPicker = true } label: {
                            Label("Import from Files", systemImage: "folder")
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .photosPicker(isPresented: $showingPhotosPicker,
                          selection: $pickerItems, matching: .videos)
            .onChange(of: pickerItems) { _, newItems in
                importPhotosItems(newItems)
                pickerItems = []
            }
            .fileImporter(isPresented: $showingFilesPicker,
                          allowedContentTypes: [.movie, .video, .mpeg4Movie],
                          allowsMultipleSelection: true) { result in
                if case let .success(urls) = result {
                    for url in urls {
                        guard url.startAccessingSecurityScopedResource() else { continue }
                        library.importFile(from: url)
                        url.stopAccessingSecurityScopedResource()
                    }
                }
            }
            .fullScreenCover(item: $selectedItem) { item in
                PlayerSheet(item: item)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "film.stack")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("No videos yet")
                .font(.headline)
            Text("Import videos from Photos or Files, or copy them from your computer with Finder. They play here and on the car screen.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
            Button("Import from Photos") { showingPhotosPicker = true }
                .buttonStyle(.borderedProminent)
        }
        .padding()
    }

    @ViewBuilder
    private func thumbnail(for item: VideoItem) -> some View {
        if let image = thumbnails[item.id] {
            Image(uiImage: image)
                .resizable()
                .aspectRatio(16 / 9, contentMode: .fill)
                .frame(width: 96, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 6))
        } else {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.secondary.opacity(0.2))
                .frame(width: 96, height: 54)
                .overlay(Image(systemName: "film").foregroundStyle(.secondary))
                .task { thumbnails[item.id] = await library.thumbnail(for: item) }
        }
    }

    private func importPhotosItems(_ items: [PhotosPickerItem]) {
        for item in items {
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self) else { return }
                let fileName = "import-\(UUID().uuidString.prefix(8)).mov"
                let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
                try? data.write(to: tempURL)
                await MainActor.run { library.importFile(from: tempURL) }
                try? FileManager.default.removeItem(at: tempURL)
            }
        }
    }
}

/// Sheet that starts playback when it appears.
private struct PlayerSheet: View {
    let item: VideoItem
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PlayerView()
                .ignoresSafeArea()
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .onAppear { PlaybackManager.shared.play(item) }
        .onDisappear { PlaybackManager.shared.pause() }
    }
}
