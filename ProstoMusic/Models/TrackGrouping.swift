import Foundation

struct TrackGroup: Identifiable {
    let tracks: [Track]
    var id: String { tracks.first?.id ?? UUID().uuidString }
    var primary: Track { tracks[0] }
    var sourceCount: Int { tracks.count }
}

enum TrackGrouping {
    static func key(for track: Track) -> String {
        "\(normalize(track.title))|\(normalize(track.artist))"
    }

    static func group(_ tracks: [Track]) -> [TrackGroup] {
        var order: [String] = []
        var buckets: [String: [Track]] = [:]
        var seenIDs = Set<String>()

        for track in tracks where seenIDs.insert(track.id).inserted {
            let key = key(for: track)
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(track)
        }

        return order.compactMap { key in
            guard let values = buckets[key], !values.isEmpty else { return nil }
            return TrackGroup(tracks: values)
        }
    }

    static func matching(_ track: Track, in tracks: [Track]) -> [Track] {
        let target = key(for: track)
        var seen = Set<String>()
        return tracks.filter { key(for: $0) == target && seen.insert($0.id).inserted }
    }

    private static func normalize(_ value: String) -> String {
        let folded = value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "ru_RU"))
        let allowed = folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
        return String(String.UnicodeScalarView(allowed))
    }
}
