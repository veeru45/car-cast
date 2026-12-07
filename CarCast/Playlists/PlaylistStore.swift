import Foundation

/// Shared, persisted store for playlist sources, so the CarPlay browsing UI
/// (which runs in the same app process, but in a different scene) sees the
/// same channels the user added on the phone.
@MainActor
final class PlaylistStore: ObservableObject {

    static let shared = PlaylistStore()

    @Published private(set) var m3uChannels: [VideoItem] = []
    @Published private(set) var xtreamAccount: XtreamClient.Account?
    @Published private(set) var xtreamCategories: [XtreamClient.Category] = []

    private struct SavedState: Codable {
        var m3uChannels: [VideoItem]
        var xtreamAccount: XtreamClient.Account?
        var xtreamCategories: [XtreamClient.Category]
    }

    private let storeURL: URL

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        storeURL = support.appendingPathComponent("playlists.json")
        if let data = try? Data(contentsOf: storeURL),
           let saved = try? JSONDecoder().decode(SavedState.self, from: data) {
            m3uChannels = saved.m3uChannels
            xtreamAccount = saved.xtreamAccount
            xtreamCategories = saved.xtreamCategories
        }
    }

    func setM3UChannels(_ channels: [VideoItem]) {
        m3uChannels = channels
        save()
    }

    func setXtream(account: XtreamClient.Account, categories: [XtreamClient.Category]) {
        xtreamAccount = account
        xtreamCategories = categories
        save()
    }

    private func save() {
        let saved = SavedState(m3uChannels: m3uChannels,
                               xtreamAccount: xtreamAccount,
                               xtreamCategories: xtreamCategories)
        guard let data = try? JSONEncoder().encode(saved) else { return }
        try? data.write(to: storeURL, options: .atomic)
    }
}
