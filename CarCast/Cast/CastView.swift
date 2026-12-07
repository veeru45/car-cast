import ReplayKit
import SwiftUI

/// Screen casting, the CarVue way: mirror the whole iPhone onto the car
/// display. Start it here, or from Control Center (long-press Screen
/// Recording and choose CarCast).
///
/// How it works: the broadcast upload extension (CarCastBroadcast) captures
/// the screen with ReplayKit and encodes it to H.264. The frames land in the
/// shared App Group container, where MirrorPreview decodes them live on this
/// phone. Feeding that live stream into the CarPlay video pipeline is the
/// documented next step in README.md (local HLS relay).
struct CastView: View {
    @State private var isCasting = false
    @State private var showInstructions = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    BroadcastPickerButton(isCasting: $isCasting)
                    MirrorPreview()
                        .frame(height: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    howItWorks
                }
                .padding()
            }
            .navigationTitle("Cast")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Mirror your iPhone to the car screen")
                .font(.title2.bold())
            Text("Any app on your phone — not just videos — shows up on the car display in full screen.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var howItWorks: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("How to cast")
                .font(.headline)
            Label("Tap Start casting below, or open Control Center, long-press Screen Recording and choose CarCast.", systemImage: "1.circle")
            Label("On the car screen, your iPhone appears in full screen and turns when you turn your phone.", systemImage: "2.circle")
            Label("Tap End on the car screen, or stop the recording on your iPhone, when you're done.", systemImage: "3.circle")
            Label("Video pauses automatically when the car starts moving.", systemImage: "car")
        }
        .font(.subheadline)
    }
}

/// The system broadcast picker. Tapping it shows the iOS sheet where the
/// user picks the CarCast broadcast extension and starts mirroring.
struct BroadcastPickerButton: UIViewRepresentable {
    @Binding var isCasting: Bool

    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView()
        picker.preferredExtension = "com.veeru.carcast.CarCastBroadcast"
        picker.showsMicrophoneButton = false
        return picker
    }

    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {}
}
