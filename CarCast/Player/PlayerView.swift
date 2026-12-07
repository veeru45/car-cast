import AVKit
import SwiftUI

/// Full-screen player on the iPhone. AirPlay is built in: tap the AirPlay
/// button (or use the route picker in the toolbar) and pick the car display
/// to beam the video straight to the car screen — the simple, Apple-blessed
/// way to watch on CarPlay without any browsing UI.
struct PlayerView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = PlaybackManager.shared.player
        controller.allowsPictureInPicturePlayback = true
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        controller.showsPlaybackControls = true
        return controller
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {}
}
