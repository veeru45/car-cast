import SwiftUI

struct ContentView: View {
    @StateObject private var library = VideoLibrary()
    @State private var selectedItem: VideoItem?

    var body: some View {
        TabView {
            LibraryView()
                .environmentObject(library)
                .tabItem { Label("Library", systemImage: "film.stack") }
            WebBrowserView()
                .tabItem { Label("Web", systemImage: "globe") }
            PlaylistsView()
                .tabItem { Label("Playlists", systemImage: "list.bullet.rectangle") }
            CastView()
                .tabItem { Label("Cast", systemImage: "airplayvideo") }
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gear") }
        }
        .onAppear {
            // Ask for location up front: the speed-based auto-pause needs it,
            // and it only runs while the app is in use.
            PlaybackManager.shared.startSpeedMonitoring()
        }
    }
}
