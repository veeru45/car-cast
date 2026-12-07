import Foundation

/// Minimal M3U / M3U8 playlist parser.
/// Handles lines like:
///   #EXTINF:-1 tvg-logo="https://…" group-title="Movies",Channel Name
///   https://example.com/stream.m3u8
enum M3UParser {
    static func parse(_ text: String) -> [VideoItem] {
        var items: [VideoItem] = []
        var pendingTitle: String?
        var pendingGroup: String?

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if line.hasPrefix("#EXTINF") {
                pendingGroup = value(of: "group-title", in: line)
                if let comma = line.lastIndex(of: ",") {
                    pendingTitle = String(line[line.index(after: comma)...]).trimmingCharacters(in: .whitespaces)
                }
            } else if line.hasPrefix("#") {
                continue // #EXTM3U header, #EXTGRP, etc.
            } else if let url = URL(string: line), url.scheme != nil {
                items.append(VideoItem(
                    title: pendingTitle ?? url.lastPathComponent,
                    url: url,
                    source: .playlist,
                    group: pendingGroup
                ))
                pendingTitle = nil
                pendingGroup = nil
            }
        }
        return items
    }

    private static func value(of attribute: String, in line: String) -> String? {
        guard let range = line.range(of: attribute + "=\"") else { return nil }
        let rest = line[range.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        return String(rest[..<end])
    }
}
