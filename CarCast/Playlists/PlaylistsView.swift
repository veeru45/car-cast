import SwiftUI

/// M3U playlists (from a link or a file) and Xtream Codes accounts.
/// CarCast is a player: it ships no channels or videos — the user adds
/// their own sources, exactly like CarVue.
struct PlaylistsView: View {
    @State private var channels: [VideoItem] = []
    @State private var m3uURLText = ""
    @State private var showingAddM3U = false
    @State private var showingAddXtream = false
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var selectedItem: VideoItem?
    @State private var xtreamAccount = XtreamClient.Account(host: "", username: "", password: "")
    @State private var xtreamCategories: [XtreamClient.Category] = []
    @State private var xtreamStreams: [XtreamClient.Stream] = []
    @State private var selectedCategory: XtreamClient.Category?

    var groupedChannels: [String: [VideoItem]] {
        Dictionary(grouping: channels, by: { $0.group ?? "All" })
    }

    var body: some View {
        NavigationStack {
            List {
                if !channels.isEmpty {
                    ForEach(groupedChannels.keys.sorted(), id: \.self) { group in
                        Section(group) {
                            ForEach(groupedChannels[group] ?? []) { item in
                                channelRow(item)
                            }
                        }
                    }
                }
                if !xtreamCategories.isEmpty {
                    Section("Xtream — Live TV") {
                        ForEach(xtreamCategories) { category in
                            Button(category.categoryName) {
                                selectedCategory = category
                                Task { await loadXtreamStreams(category) }
                            }
                        }
                    }
                }
                if !xtreamStreams.isEmpty {
                    Section(selectedCategory?.categoryName ?? "Streams") {
                        ForEach(xtreamStreams) { stream in
                            Button(stream.name) {
                                if let url = XtreamClient(account: xtreamAccount).liveStreamURL(streamId: stream.streamId) {
                                    selectedItem = VideoItem(title: stream.name, url: url, source: .playlist)
                                }
                            }
                        }
                    }
                }
                if channels.isEmpty && xtreamCategories.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("No sources yet")
                            .font(.headline)
                        Text("Add an M3U playlist link or an Xtream Codes account. Streams appear here and on the car screen.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical)
                }
            }
            .navigationTitle("Playlists")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { showingAddM3U = true } label: {
                            Label("Add M3U playlist", systemImage: "list.bullet")
                        }
                        Button { showingAddXtream = true } label: {
                            Label("Add Xtream Codes account", systemImage: "tv")
                        }
                    } label: { Image(systemName: "plus") }
                }
            }
            .alert("Couldn't load playlist", isPresented: .constant(errorMessage != nil)) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
            .sheet(isPresented: $showingAddM3U) { addM3USheet }
            .sheet(isPresented: $showingAddXtream) { addXtreamSheet }
            .fullScreenCover(item: $selectedItem) { item in
                PlayerSheet(item: item)
            }
        }
    }

    private func channelRow(_ item: VideoItem) -> some View {
        Button { selectedItem = item } label: {
            HStack {
                Image(systemName: "play.tv")
                    .foregroundStyle(.secondary)
                Text(item.title).lineLimit(1)
                Spacer()
                Image(systemName: "play.circle.fill")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var addM3USheet: some View {
        NavigationStack {
            Form {
                Section("M3U / M3U8 playlist") {
                    TextField("https://example.com/playlist.m3u", text: $m3uURLText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                }
                Section {
                    Button("Load playlist") {
                        Task { await loadM3U() }
                    }
                    .disabled(m3uURLText.isEmpty || isLoading)
                }
            }
            .navigationTitle("Add playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showingAddM3U = false }
                }
            }
        }
    }

    private var addXtreamSheet: some View {
        NavigationStack {
            Form {
                Section("Xtream Codes account") {
                    TextField("Server, e.g. https://example.com:8080", text: $xtreamAccount.host)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    TextField("Username", text: $xtreamAccount.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Password", text: $xtreamAccount.password)
                }
                Section {
                    Button("Connect") {
                        Task { await loadXtreamCategories() }
                    }
                    .disabled(xtreamAccount.host.isEmpty || isLoading)
                }
            }
            .navigationTitle("Xtream Codes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showingAddXtream = false }
                }
            }
        }
    }

    private func loadM3U() async {
        guard let url = URL(string: m3uURLText.trimmingCharacters(in: .whitespaces)) else {
            errorMessage = "That doesn't look like a valid URL."
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            guard let text = String(data: data, encoding: .utf8) else {
                errorMessage = "Couldn't read the playlist file."
                return
            }
            let parsed = M3UParser.parse(text)
            if parsed.isEmpty {
                errorMessage = "No channels found in that playlist."
            } else {
                channels = parsed
                await PlaylistStore.shared.setM3UChannels(parsed)
                showingAddM3U = false
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadXtreamCategories() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let categories = try await XtreamClient(account: xtreamAccount).liveCategories()
            xtreamCategories = categories
            await PlaylistStore.shared.setXtream(account: xtreamAccount, categories: categories)
            showingAddXtream = false
        } catch {
            errorMessage = "Couldn't connect. Check the server, username and password."
        }
    }

    private func loadXtreamStreams(_ category: XtreamClient.Category) async {
        do {
            xtreamStreams = try await XtreamClient(account: xtreamAccount)
                .liveStreams(categoryId: category.categoryId)
        } catch {
            errorMessage = "Couldn't load streams for that category."
        }
    }
}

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
