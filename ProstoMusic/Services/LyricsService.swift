import Foundation

struct TimedLyricWord: Identifiable {
    let id: Int
    let text: String
    let start: TimeInterval
}

struct TimedLyricLine: Identifiable {
    let id: Int
    let start: TimeInterval
    let words: [TimedLyricWord]
    var text: String { words.map(\.text).joined(separator: " ") }
}

struct LyricsDocument {
    let lines: [TimedLyricLine]
    let isSynchronized: Bool
}

@MainActor
final class LyricsService: ObservableObject {
    @Published private(set) var document: LyricsDocument?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private var activeTrackID: String?
    private var requestTask: Task<Void, Never>?

    func load(for track: Track) async {
        guard activeTrackID != track.id || document == nil else { return }
        requestTask?.cancel()
        activeTrackID = track.id
        document = nil
        errorMessage = nil
        isLoading = true

        do {
            let result = try await fetchLyrics(for: track)
            try Task.checkCancellation()
            guard activeTrackID == track.id else { return }
            document = result
            if result == nil { errorMessage = "Текст для этой песни не найден." }
        } catch is CancellationError {
            return
        } catch {
            guard activeTrackID == track.id else { return }
            errorMessage = "Не удалось загрузить текст. Проверь подключение к интернету."
        }
        isLoading = false
    }

    private func fetchLyrics(for track: Track) async throws -> LyricsDocument? {
        var components = URLComponents(string: "https://lrclib.net/api/get")!
        components.queryItems = [
            URLQueryItem(name: "artist_name", value: track.artist),
            URLQueryItem(name: "track_name", value: track.title),
            URLQueryItem(name: "album_name", value: track.album),
            URLQueryItem(name: "duration", value: String(Int(track.duration.rounded())))
        ]
        if let url = components.url, let record = try? await request(url, as: LRCLibRecord.self) {
            if let synced = record.syncedLyrics, !synced.isEmpty {
                let lines = Self.parseLRC(synced)
                if !lines.isEmpty { return LyricsDocument(lines: lines, isSynchronized: true) }
            }
            if let plain = record.plainLyrics, !plain.isEmpty {
                return LyricsDocument(lines: Self.parsePlain(plain), isSynchronized: false)
            }
        }

        var search = URLComponents(string: "https://lrclib.net/api/search")!
        search.queryItems = [
            URLQueryItem(name: "artist_name", value: track.artist),
            URLQueryItem(name: "track_name", value: track.title)
        ]
        guard let searchURL = search.url else { return nil }
        let records = try await request(searchURL, as: [LRCLibRecord].self)
        let normalizedTitle = Self.normalize(track.title)
        let normalizedArtist = Self.normalize(track.artist)
        let best = records.first {
            Self.normalize($0.trackName ?? "") == normalizedTitle &&
            Self.normalize($0.artistName ?? "") == normalizedArtist
        } ?? records.first {
            Self.normalize($0.trackName ?? "").contains(normalizedTitle) ||
            normalizedTitle.contains(Self.normalize($0.trackName ?? ""))
        }
        guard let best else { return nil }
        if let synced = best.syncedLyrics, !synced.isEmpty {
            let lines = Self.parseLRC(synced)
            if !lines.isEmpty { return LyricsDocument(lines: lines, isSynchronized: true) }
        }
        if let plain = best.plainLyrics, !plain.isEmpty {
            return LyricsDocument(lines: Self.parsePlain(plain), isSynchronized: false)
        }
        return nil
    }

    private func request<T: Decodable>(_ url: URL, as type: T.Type) async throws -> T {
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("ProstoMusic/2.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private static func parseLRC(_ source: String) -> [TimedLyricLine] {
        let pattern = #"\[(\d{2}):(\d{2})\.(\d{2,3})\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        var entries: [(time: TimeInterval, text: String)] = []
        for rawLine in source.components(separatedBy: .newlines) {
            let range = NSRange(rawLine.startIndex..., in: rawLine)
            let matches = regex.matches(in: rawLine, range: range)
            guard !matches.isEmpty else { continue }
            let text = regex.stringByReplacingMatches(in: rawLine, range: range, withTemplate: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            for match in matches {
                guard let minuteRange = Range(match.range(at: 1), in: rawLine),
                      let secondRange = Range(match.range(at: 2), in: rawLine),
                      let fractionRange = Range(match.range(at: 3), in: rawLine),
                      let minutes = Double(rawLine[minuteRange]),
                      let seconds = Double(rawLine[secondRange]),
                      let fraction = Double(rawLine[fractionRange]) else { continue }
                let divisor = rawLine[fractionRange].count == 3 ? 1000.0 : 100.0
                entries.append((minutes * 60 + seconds + fraction / divisor, text))
            }
        }
        entries.sort { $0.time < $1.time }
        return entries.enumerated().map { index, entry in
            let nextStart = index + 1 < entries.count ? entries[index + 1].time : entry.time + 4
            let lineDuration = max(nextStart - entry.time, 1.2)
            let parts = entry.text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            let weights = parts.map { Double(max($0.count, 1) + 1) }
            let totalWeight = max(weights.reduce(0, +), 1)
            var cursor = entry.time
            let words = parts.enumerated().map { wordIndex, part -> TimedLyricWord in
                let word = TimedLyricWord(id: wordIndex, text: part, start: cursor)
                cursor += lineDuration * weights[wordIndex] / totalWeight
                return word
            }
            return TimedLyricLine(id: index, start: entry.time, words: words)
        }
    }

    private static func parsePlain(_ source: String) -> [TimedLyricLine] {
        source.components(separatedBy: .newlines).enumerated().compactMap { index, raw in
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            let words = text.split(whereSeparator: { $0.isWhitespace }).enumerated().map {
                TimedLyricWord(id: $0.offset, text: String($0.element), start: 0)
            }
            return TimedLyricLine(id: index, start: 0, words: words)
        }
    }

    private static func normalize(_ value: String) -> String {
        let folded = value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        return String(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    private struct LRCLibRecord: Decodable {
        let trackName: String?
        let artistName: String?
        let plainLyrics: String?
        let syncedLyrics: String?
    }
}
