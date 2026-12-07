import SwiftUI

struct SettingsView: View {
    @StateObject private var playback = PlaybackManager.shared

    var body: some View {
        NavigationStack {
            Form {
                Section("Safety") {
                    Toggle("Pause video when the car starts moving",
                           isOn: $playback.pauseWhenMoving)
                    Text("CarPlay already suspends video while driving. This also pauses playback on the phone itself once you pass about 5 mph.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section("About") {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text("1.0 (CarPlay video)")
                            .foregroundStyle(.secondary)
                    }
                    Text("CarCast is a player. It includes no channels, movies or videos — you add your own files and sources. Video on the car screen only plays while parked, and only in cars that support the video-in-car feature.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
        }
    }
}
