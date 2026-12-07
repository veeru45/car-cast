import Foundation

/// One playable video, wherever it comes from: a file on the phone,
/// a web page (YouTube etc.), an M3U channel or an Xtream stream.
struct VideoItem: Identifiable, Codable, Equatable, Hashable {
    enum Source: String, Codable {
        case library   // local file in the app sandbox
        case web       // a web URL (YouTube, etc.)
        case playlist  // M3U / Xtream channel or VOD
        case mirror    // live screen mirror (ReplayKit broadcast)
    }

    var id: UUID
    var title: String
    var urlString: String
    var source: Source
    var group: String?      // playlist category, e.g. "Movies"
    var duration: Double?   // seconds, when known

    var url: URL? { URL(string: urlString) }

    init(id: UUID = UUID(), title: String, url: URL, source: Source,
         group: String? = nil, duration: Double? = nil) {
        self.id = id
        self.title = title
        self.urlString = url.absoluteString
        self.source = source
        self.group = group
        self.duration = duration
    }
}
