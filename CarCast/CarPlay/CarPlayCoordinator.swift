import CarPlay
import CoreMedia
import UIKit

/// Builds the CarPlay browsing UI and drives playback on the car screen.
///
/// iOS 27 video apps (WWDC26 session 212, "Rev up your CarPlay app"):
/// browse with the CarPlay framework, play with AVPlayer, and the system
/// presents the video on the car display while parked. If the car reports
/// video unavailable (e.g. while driving), playback falls back to audio-only
/// automatically — there is nothing for the app to do.
///
/// Requirements, enforced by the system, not by this code:
/// - the `CarPlay video` entitlement (plus `CarPlay audio` so the app also
///   appears in cars without the video-in-car feature)
/// - the car must support the video-in-car feature, or the app won't appear
///   on the CarPlay home screen at all
@MainActor
final class CarPlayCoordinator: NSObject {

    private weak var interfaceController: CPInterfaceController?
    private let playback = PlaybackManager.shared
    private let library = VideoLibrary()
    private let store = PlaylistStore.shared
    private let nowPlayingTemplate = CPNowPlayingTemplate.shared

    private var observers: [NSObjectProtocol] = []

    init(interfaceController: CPInterfaceController) {
        self.interfaceController = interfaceController
        super.init()
    }

    func connect() {
        guard let interfaceController else { return }
        interfaceController.setRootTemplate(rootTemplate(), animated: false, completion: nil)
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .carCastPlaybackItemChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshVisibleLists() }
        })
        observers.append(center.addObserver(forName: .carCastPlaybackStateChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshVisibleLists() }
        })
        observers.append(center.addObserver(forName: .carCastLibraryChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshVisibleLists() }
        })
    }

    /// Called when CarPlay disconnects: drop the NotificationCenter
    /// registrations (the closures only hold self weakly, so nothing leaks,
    /// but the registrations themselves would otherwise linger).
    func disconnect() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
    }

    // MARK: - Root

    private func rootTemplate() -> CPGridTemplate {
        let libraryButton = CPGridButton(titleVariants: ["Library"], image: gridImage("film.stack")) { [weak self] _, completion in
            self?.pushLibrary()
            completion()
        }
        let playlistsButton = CPGridButton(titleVariants: ["Playlists"], image: gridImage("list.bullet.rectangle")) { [weak self] _, completion in
            self?.pushPlaylists()
            completion()
        }
        let webButton = CPGridButton(titleVariants: ["Web"], image: gridImage("globe")) { [weak self] _, completion in
            self?.pushWebShortcuts()
            completion()
        }
        let nowPlayingButton = CPGridButton(titleVariants: ["Now Playing"], image: gridImage("play.circle")) { [weak self] _, completion in
            if let self, let interfaceController = self.interfaceController {
                interfaceController.pushTemplate(self.nowPlayingTemplate, animated: true, completion: nil)
            }
            completion()
        }
        return CPGridTemplate(title: "CarCast",
                              gridButtons: [libraryButton, playlistsButton, webButton, nowPlayingButton])
    }

    private func gridImage(_ systemName: String) -> UIImage {
        UIImage(systemName: systemName) ?? UIImage()
    }

    // MARK: - Library

    private func pushLibrary() {
        let items = library.items.map { listItem(for: $0) }
        let section = CPListSection(items: items)
        let template = CPListTemplate(title: "Library", sections: [section])
        interfaceController?.pushTemplate(template, animated: true, completion: nil)
        libraryTemplate = template
    }

    private var libraryTemplate: CPListTemplate?

    // MARK: - Playlists

    private func pushPlaylists() {
        var sections: [CPListSection] = []
        let grouped = Dictionary(grouping: store.m3uChannels, by: { $0.group ?? "All" })
        for group in grouped.keys.sorted() {
            sections.append(CPListSection(items: (grouped[group] ?? []).map { listItem(for: $0) },
                                          header: group, sectionIndexTitle: nil))
        }
        if !store.xtreamCategories.isEmpty {
            let categoryItems = store.xtreamCategories.map { category in
                let item = CPListItem(text: category.categoryName, detailText: "Xtream live TV",
                                      image: nil, showsDisclosureIndicator: true)
                item.handler = { [weak self] _, completion in
                    self?.pushXtreamStreams(category)
                    completion()
                }
                return item
            }
            sections.append(CPListSection(items: categoryItems, header: "Xtream", sectionIndexTitle: nil))
        }
        let template = CPListTemplate(
            title: "Playlists",
            sections: sections.isEmpty
                ? [CPListSection(items: [CPListItem(text: "No playlists yet",
                                                     detailText: "Add an M3U playlist or Xtream account on your iPhone",
                                                     image: nil, showsDisclosureIndicator: false)])]
                : sections
        )
        interfaceController?.pushTemplate(template, animated: true, completion: nil)
        playlistsTemplate = template
    }

    private var playlistsTemplate: CPListTemplate?

    private func pushXtreamStreams(_ category: XtreamClient.Category) {
        guard let account = store.xtreamAccount else { return }
        let template = CPListTemplate(title: category.categoryName, sections: [
            CPListSection(items: [CPListItem(text: "Loading…", detailText: nil,
                                             image: nil, showsDisclosureIndicator: false)])
        ])
        interfaceController?.pushTemplate(template, animated: true, completion: nil)
        Task {
            do {
                let streams = try await XtreamClient(account: account)
                    .liveStreams(categoryId: category.categoryId)
                let items = streams.compactMap { stream -> CPListItem? in
                    guard let url = XtreamClient(account: account).liveStreamURL(streamId: stream.streamId) else { return nil }
                    return listItem(for: VideoItem(title: stream.name, url: url,
                                                   source: .playlist, group: category.categoryName))
                }
                await MainActor.run {
                    template.updateSections([CPListSection(items: items)])
                }
            } catch {
                await MainActor.run {
                    template.updateSections([CPListSection(items: [
                        CPListItem(text: "Couldn't load streams",
                                   detailText: "Check the Xtream account on your iPhone",
                                   image: nil, showsDisclosureIndicator: false)
                    ])])
                }
            }
        }
    }

    // MARK: - Web shortcuts

    private func pushWebShortcuts() {
        let shortcuts = ["YouTube", "YouTube Music", "Vimeo", "Twitch"]
        let items = shortcuts.map { name in
            let item = CPListItem(text: name,
                                  detailText: "Browse on your iPhone, then AirPlay to the car",
                                  image: nil, showsDisclosureIndicator: false)
            item.handler = { [weak self] _, completion in
                self?.showBrowseOnPhoneAlert()
                completion()
            }
            return item
        }
        let template = CPListTemplate(title: "Web", sections: [CPListSection(items: items)])
        interfaceController?.pushTemplate(template, animated: true, completion: nil)
    }

    private func showBrowseOnPhoneAlert() {
        let alert = CPAlertTemplate(
            titleVariants: ["Browse on your iPhone"],
            actions: [CPAlertAction(title: "OK", style: .default) { _, completion in completion() }]
        )
        interfaceController?.presentTemplate(alert, animated: true, completion: nil)
    }

    // MARK: - List items & playback

    /// One row per video. The CPPlaybackConfiguration (iOS 26.4+) tells the
    /// system to present it as video with a progress bar, and tapping the row
    /// starts playback through the shared AVPlayer.
    private func listItem(for video: VideoItem) -> CPListItem {
        let item = CPListItem(text: video.title, detailText: video.group,
                              image: nil, showsDisclosureIndicator: false)
        applyPlaybackConfig(to: item, for: video)
        item.handler = { [weak self] _, completion in
            self?.play(video)
            completion()
        }
        return item
    }

    private func applyPlaybackConfig(to item: CPListItem, for video: VideoItem) {
        if #available(iOS 26.4, *) {
            let isCurrent = playback.currentItem?.id == video.id
            let action: CPPlaybackConfiguration.Action =
                (isCurrent && playback.isPlaying) ? .pause : .play
            let elapsed = CMTime(seconds: isCurrent ? playback.elapsed : 0,
                                 preferredTimescale: 600)
            let duration = CMTime(seconds: isCurrent
                                    ? playback.duration
                                    : (video.duration ?? 0),
                                  preferredTimescale: 600)
            item.playbackConfiguration = CPPlaybackConfiguration(
                preferredPresentation: .video,
                playbackAction: action,
                elapsedTime: elapsed,
                duration: duration
            )
            item.isPlaying = isCurrent && playback.isPlaying
        }
    }

    private func play(_ video: VideoItem) {
        playback.play(video)
        interfaceController?.pushTemplate(nowPlayingTemplate, animated: true, completion: nil)
        refreshVisibleLists()
    }

    /// Rebuild the visible list templates so progress bars and play/pause
    /// states stay accurate. Cheap enough to run on every playback change.
    private func refreshVisibleLists() {
        if libraryTemplate != nil { rebuildLibrarySections() }
        if playlistsTemplate != nil { rebuildPlaylistSections() }
    }

    private func rebuildLibrarySections() {
        libraryTemplate?.updateSections([
            CPListSection(items: library.items.map { listItem(for: $0) })
        ])
    }

    private func rebuildPlaylistSections() {
        guard let playlistsTemplate else { return }
        let grouped = Dictionary(grouping: store.m3uChannels, by: { $0.group ?? "All" })
        var sections: [CPListSection] = grouped.keys.sorted().map { group in
            CPListSection(items: (grouped[group] ?? []).map { listItem(for: $0) },
                          header: group, sectionIndexTitle: nil)
        }
        if !store.xtreamCategories.isEmpty {
            sections.append(CPListSection(
                items: store.xtreamCategories.map { category in
                    let item = CPListItem(text: category.categoryName, detailText: "Xtream live TV",
                                          image: nil, showsDisclosureIndicator: true)
                    item.handler = { [weak self] _, completion in
                        self?.pushXtreamStreams(category)
                        completion()
                    }
                    return item
                },
                header: "Xtream", sectionIndexTitle: nil))
        }
        playlistsTemplate.updateSections(sections)
    }
}
