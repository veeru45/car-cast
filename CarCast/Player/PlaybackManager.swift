import AVFoundation
import Combine
import CoreLocation
import MediaPlayer
import UIKit

/// Owns the single AVPlayer used by the iPhone UI, AirPlay and CarPlay.
/// Video is only ever shown while parked: iOS suspends CarPlay video when the
/// car moves, and this manager additionally pauses iPhone playback when the
/// phone itself is moving faster than ~5 mph (same idea as CarVue's
/// speed-based pause). The toggle lives in Settings.
final class PlaybackManager: NSObject, ObservableObject {

    static let shared = PlaybackManager()

    let player: AVPlayer = {
        let p = AVPlayer()
        p.allowsExternalPlayback = true
        p.usesExternalPlaybackWhileExternalScreenIsActive = true
        return p
    }()

    @Published private(set) var currentItem: VideoItem?
    @Published private(set) var isPlaying = false
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var duration: Double = 0

    /// Pause iPhone playback automatically while the phone is moving.
    @Published var pauseWhenMoving = true
    /// Speed (m/s) above which playback pauses. ~5 mph = 2.2 m/s.
    var movingSpeedThreshold: Double = 2.2

    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var locationManager: CLLocationManager?
    private var cancellables = Set<AnyCancellable>()

    private override init() {
        super.init()
        configureAudioSession()
        observePlayer()
        setupRemoteCommands()
    }

    // MARK: - Playback

    func play(_ item: VideoItem) {
        guard let url = item.url else { return }
        currentItem = item
        let asset = AVURLAsset(url: url)
        let playerItem = AVPlayerItem(asset: asset)
        player.replaceCurrentItem(with: playerItem)
        player.play()
        updateNowPlaying()
        NotificationCenter.default.post(name: .carCastPlaybackItemChanged, object: item)
    }

    func play(url: URL, title: String, source: VideoItem.Source) {
        play(VideoItem(title: title, url: url, source: source))
    }

    func togglePlayPause() {
        isPlaying ? player.pause() : player.play()
    }

    func pause() { player.pause() }

    func seek(to seconds: Double) {
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
    }

    func seek(by seconds: Double) {
        let current = player.currentTime().seconds
        seek(to: max(0, current + seconds))
    }

    // MARK: - Setup

    private func configureAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .moviePlayback, options: [])
            try session.setActive(true)
        } catch {
            print("CarCast: audio session failed: \(error)")
        }
    }

    private func observePlayer() {
        statusObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            DispatchQueue.main.async {
                self?.isPlaying = player.timeControlStatus == .playing
                self?.updateNowPlaying()
                NotificationCenter.default.post(name: .carCastPlaybackStateChanged, object: nil)
            }
        }
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            guard let self else { return }
            self.elapsed = time.seconds
            if let duration = self.player.currentItem?.duration.seconds, duration.isFinite {
                self.duration = duration
            }
            self.updateNowPlayingElapsed()
        }
    }

    // MARK: - Now Playing (drives the CarPlay Now Playing template)

    private func updateNowPlaying() {
        guard let item = currentItem else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: item.title,
            // Tell the system this is video, so CarPlay presents it as video
            // (when parked) instead of audio-only.
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = elapsed
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func updateNowPlayingElapsed() {
        guard var info = MPNowPlayingInfoCenter.default().nowPlayingInfo else { return }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = elapsed
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            self?.player.play()
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            self?.player.pause()
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.togglePlayPause()
            return .success
        }
        center.skipForwardCommand.preferredIntervals = [NSNumber(value: 15)]
        center.skipForwardCommand.addTarget { [weak self] _ in
            self?.seek(by: 15)
            return .success
        }
        center.skipBackwardCommand.preferredIntervals = [NSNumber(value: 15)]
        center.skipBackwardCommand.addTarget { [weak self] _ in
            self?.seek(by: -15)
            return .success
        }
    }

    // MARK: - Speed-based auto-pause

    func startSpeedMonitoring() {
        let manager = CLLocationManager()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.requestWhenInUseAuthorization()
        manager.startUpdatingLocation()
        locationManager = manager
    }
}

extension PlaybackManager: CLLocationManagerDelegate {
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard pauseWhenMoving, isPlaying, let speed = locations.last?.speed, speed >= 0 else { return }
        if speed > movingSpeedThreshold {
            player.pause()
        }
    }
}

extension Notification.Name {
    static let carCastPlaybackItemChanged = Notification.Name("carCastPlaybackItemChanged")
    static let carCastPlaybackStateChanged = Notification.Name("carCastPlaybackStateChanged")
    static let carCastLibraryChanged = Notification.Name("carCastLibraryChanged")
}
