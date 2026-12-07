import AVKit
import SwiftUI
import WebKit

/// A browser made for video: open YouTube (or any site), tap a video and it
/// plays full-screen. Use the AirPlay route picker in the toolbar to send it
/// to the car display.
struct WebBrowserView: View {
    @State private var addressText = "https://www.youtube.com"
    @State private var currentURL = URL(string: "https://www.youtube.com")!
    @State private var canGoBack = false
    @State private var canGoForward = false
    @State private var isLoading = false
    @State private var webView = WKWebView()

    private let shortcuts: [(name: String, url: String)] = [
        ("YouTube", "https://www.youtube.com"),
        ("YouTube Music", "https://music.youtube.com"),
        ("Vimeo", "https://vimeo.com"),
        ("Dailymotion", "https://www.dailymotion.com"),
        ("Twitch", "https://www.twitch.tv"),
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                addressBar
                shortcutRow
                WebView(url: $currentURL,
                        webView: $webView,
                        canGoBack: $canGoBack,
                        canGoForward: $canGoForward,
                        isLoading: $isLoading)
            }
            .navigationTitle("Web")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .bottomBar) {
                    Button { webView.goBack() } label: {
                        Image(systemName: "chevron.left")
                    }
                    .disabled(!canGoBack)
                    Button { webView.goForward() } label: {
                        Image(systemName: "chevron.right")
                    }
                    .disabled(!canGoForward)
                    Spacer()
                    if isLoading { ProgressView() }
                    Spacer()
                    AirPlayButton()
                    Button { webView.reload() } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
        }
    }

    private var addressBar: some View {
        HStack {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Search or enter a website", text: $addressText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .onSubmit { navigate() }
            if !addressText.isEmpty {
                Button { addressText = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
            }
            Button("Go", action: navigate)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private var shortcutRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(shortcuts, id: \.name) { shortcut in
                    Button(shortcut.name) {
                        addressText = shortcut.url
                        navigate()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(.horizontal)
        }
        .padding(.bottom, 8)
    }

    private func navigate() {
        var text = addressText.trimmingCharacters(in: .whitespaces)
        if !text.contains("://") {
            if text.contains(".") && !text.contains(" ") {
                text = "https://" + text
            } else {
                text = "https://www.youtube.com/results?search_query=" +
                    (text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? text)
            }
        }
        guard let url = URL(string: text) else { return }
        addressText = text
        currentURL = url
    }
}

/// WKWebView wrapper. Inline playback on, no user gesture required for
/// media, so videos start with a tap.
private struct WebView: UIViewRepresentable {
    @Binding var url: URL
    @Binding var webView: WKWebView
    @Binding var canGoBack: Bool
    @Binding var canGoForward: Bool
    @Binding var isLoading: Bool

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.allowsBackForwardNavigationGestures = true
        DispatchQueue.main.async { webView = view }
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if uiView.url != url {
            uiView.load(URLRequest(url: url))
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: WebView
        init(parent: WebView) { self.parent = parent }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.canGoBack = webView.canGoBack
            parent.canGoForward = webView.canGoForward
            parent.isLoading = false
            // Keep the binding in sync with where the user actually navigated,
            // otherwise updateUIView would reload the original URL.
            if let current = webView.url {
                parent.url = current
            }
        }
        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            parent.isLoading = true
        }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            parent.isLoading = false
        }
    }
}

/// The system AirPlay route picker (the same control as Control Center).
struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = true
        picker.activeTintColor = .systemBlue
        return picker
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
