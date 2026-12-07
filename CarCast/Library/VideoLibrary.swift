import AVFoundation
import Foundation
import PhotosUI
import UIKit

/// Local videos imported from Photos or Files, kept in the app sandbox
/// under Documents/Videos and indexed in a small JSON file.
@MainActor
final class VideoLibrary: ObservableObject {

    @Published private(set) var items: [VideoItem] = []

    private let videosDirectory: URL
    private let indexURL: URL

    init() {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        videosDirectory = documents.appendingPathComponent("Videos", isDirectory: true)
        indexURL = documents.appendingPathComponent("library.json")
        try? FileManager.default.createDirectory(at: videosDirectory, withIntermediateDirectories: true)
        load()
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode([VideoItem].self, from: data) else {
            items = []
            return
        }
        // Drop entries whose file is gone.
        items = decoded.filter { $0.url?.isFileURL == true
            ? FileManager.default.fileExists(atPath: $0.url!.path)
            : true }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: indexURL, options: .atomic)
        NotificationCenter.default.post(name: .carCastLibraryChanged, object: nil)
    }

    // MARK: - Import

    /// Copy a file URL from Files into the sandbox and index it.
    func importFile(from sourceURL: URL, title: String? = nil) {
        let fileName = sourceURL.lastPathComponent
        let destination = videosDirectory.appendingPathComponent(uniqueFileName(fileName))
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: sourceURL, to: destination)
        } catch {
            print("CarCast: import failed: \(error)")
            return
        }
        let item = VideoItem(title: title ?? fileName, url: destination, source: .library)
        items.append(item)
        save()
    }

    /// Export a Photos asset to the sandbox (PHPicker hands us a file URL).
    func importPhotosAsset(_ assetURL: URL) {
        importFile(from: assetURL)
    }

    func remove(_ item: VideoItem) {
        if let url = item.url, url.isFileURL {
            try? FileManager.default.removeItem(at: url)
        }
        items.removeAll { $0.id == item.id }
        save()
    }

    func rename(_ item: VideoItem, to newTitle: String) {
        guard let index = items.firstIndex(of: item) else { return }
        items[index].title = newTitle
        save()
    }

    // MARK: - Thumbnails

    /// First-frame thumbnail for a local video, for the library grid.
    nonisolated func thumbnail(for item: VideoItem) async -> UIImage? {
        guard let url = item.url else { return nil }
        let asset = AVAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 320, height: 180)
        do {
            let time = CMTime(seconds: 1, preferredTimescale: 600)
            let image = try await generator.image(at: time).image
            return UIImage(cgImage: image)
        } catch {
            return nil
        }
    }

    private func uniqueFileName(_ name: String) -> String {
        var candidate = name
        var counter = 1
        while FileManager.default.fileExists(atPath: videosDirectory.appendingPathComponent(candidate).path) {
            let base = (name as NSString).deletingPathExtension
            let ext = (name as NSString).pathExtension
            candidate = "\(base)-\(counter).\(ext)"
            counter += 1
        }
        return candidate
    }
}
