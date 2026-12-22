import Foundation
import Combine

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
    let isWordSynchronized: Bool
}

@MainActor
final class LyricsService: ObservableObject {
    @Published private(set) var document: LyricsDocument?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private var activeTrackID: String?

    func load(for track: Track) async {
        guard activeTrackID != track.id || document == nil else { return }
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
            URLQueryItem(name: "track_name", value: track.title)
        ]
        if !track.album.isEmpty {
            components.queryItems?.append(URLQueryItem(name: "album_name", value: track.album))
        }
        if track.duration >= 1 && track.duration <= 3600 {
            components.queryItems?.append(URLQueryItem(name: "duration", value: String(Int(track.duration.rounded()))))
        }

        if let url = components.url, let record = try? await request(url, as: LRCLibRecord.self) {
            if let lyricsFile = record.lyricsfile,
               let document = Self.parseLyricsFile(lyricsFile) {
                return document
            }
            if let synced = record.syncedLyrics, !synced.isEmpty {
                let lines = Self.parseLRC(synced)
                if !lines.isEmpty {
                    return LyricsDocument(lines: lines, isSynchronized: true, isWordSynchronized: false)
                }
            }
            if let plain = record.plainLyrics, !plain.isEmpty {
                return LyricsDocument(lines: Self.parsePlain(plain), isSynchronized: false, isWordSynchronized: false)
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
        if let lyricsFile = best.lyricsfile,
           let document = Self.parseLyricsFile(lyricsFile) {
            return document
        }
        if let synced = best.syncedLyrics, !synced.isEmpty {
            let lines = Self.parseLRC(synced)
            if !lines.isEmpty {
                return LyricsDocument(lines: lines, isSynchronized: true, isWordSynchronized: false)
            }
        }
        if let plain = best.plainLyrics, !plain.isEmpty {
            return LyricsDocument(lines: Self.parsePlain(plain), isSynchronized: false, isWordSynchronized: false)
        }
        return nil
    }

    private func request<T: Decodable>(_ url: URL, as type: T.Type) async throws -> T {
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("ProstoMusic/2.0 (https://github.com/eldar2013/ProstoMusic)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private static func parseLyricsFile(_ source: String) -> LyricsDocument? {
        struct ParsedWord {
            var text: String
            var start: Double?
        }
        struct ParsedLine {
            var text: String
            var start: Double?
            var end: Double?
            var words: [ParsedWord] = []
        }

        var parsed: [ParsedLine] = []
        var inLines = false
        var inWords = false
        var currentWordIndex: Int?

        for raw in source.components(separatedBy: .newlines) {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed == "lines:" {
                inLines = true
                continue
            }
            if !inLines { continue }
            if trimmed == "plain:" || trimmed == "metadata:" { break }

            if raw.hasPrefix("  - text:") {
                let value = String(raw.dropFirst("  - text:".count))
                parsed.append(ParsedLine(text: yamlScalar(value), start: nil, end: nil))
                inWords = false
                currentWordIndex = nil
                continue
            }

            guard !parsed.isEmpty else { continue }
            if raw.hasPrefix("    words:") {
                inWords = true
                currentWordIndex = nil
                continue
            }

            if inWords && raw.hasPrefix("      - text:") {
                let value = String(raw.dropFirst("      - text:".count))
                parsed[parsed.count - 1].words.append(ParsedWord(text: yamlScalar(value), start: nil))
                currentWordIndex = parsed[parsed.count - 1].words.count - 1
                continue
            }

            if inWords, let wordIndex = currentWordIndex {
                if raw.hasPrefix("        start_ms:") {
                    let value = String(raw.dropFirst("        start_ms:".count)).trimmingCharacters(in: .whitespaces)
                    parsed[parsed.count - 1].words[wordIndex].start = Double(value)
                }
                continue
            }

            if raw.hasPrefix("    start_ms:") {
                let value = String(raw.dropFirst("    start_ms:".count)).trimmingCharacters(in: .whitespaces)
                parsed[parsed.count - 1].start = Double(value)
            } else if raw.hasPrefix("    end_ms:") {
                let value = String(raw.dropFirst("    end_ms:".count)).trimmingCharacters(in: .whitespaces)
                parsed[parsed.count - 1].end = Double(value)
            }
        }

        guard !parsed.isEmpty else { return nil }
        let hasWordSync = parsed.contains { !$0.words.isEmpty && $0.words.allSatisfy { $0.start != nil } }
        let hasLineSync = parsed.contains { $0.start != nil }
        guard hasLineSync || hasWordSync else { return nil }

        let lines = parsed.enumerated().map { index, item -> TimedLyricLine in
            let nextStart = index + 1 < parsed.count ? parsed[index + 1].start : nil
            let lineStart = item.start ?? item.words.first?.start ?? 0
            let fallbackEnd = item.end ?? nextStart ?? (lineStart + 4_000)
            let duration = max(fallbackEnd - lineStart, 1_200)
            let parts = item.text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            let weights = parts.map { Double(max($0.count, 1) + 1) }
            let totalWeight = max(weights.reduce(0, +), 1)
            var cursor = lineStart
            let words: [TimedLyricWord]
            if !item.words.isEmpty {
                words = item.words.enumerated().map { wordIndex, word in
                    let start = word.start ?? cursor
                    if word.start == nil {
                        cursor += duration * (weights.isEmpty ? 1 : weights[min(wordIndex, weights.count - 1)]) / totalWeight
                    } else {
                        cursor = start
                    }
                    return TimedLyricWord(id: wordIndex, text: word.text, start: start / 1000)
                }
            } else {
                words = parts.enumerated().map { wordIndex, part in
                    let word = TimedLyricWord(id: wordIndex, text: part, start: cursor / 1000)
                    cursor += duration * weights[wordIndex] / totalWeight
                    return word
                }
            }
            return TimedLyricLine(id: index, start: lineStart / 1000, words: words)
        }
        return LyricsDocument(lines: lines, isSynchronized: true, isWordSynchronized: hasWordSync)
    }

    private static func yamlScalar(_ raw: String) -> String {
        let value = raw.trimmingCharacters(in: .whitespaces)
        if value.count >= 2, value.first == "'", value.last == "'" {
            return String(value.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
        }
        if value.count >= 2, value.first == "\"", value.last == "\"" {
            if let decoded = try? JSONDecoder().decode(String.self, from: Data(value.utf8)) { return decoded }
            return String(value.dropFirst().dropLast())
        }
        return value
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
        let hasWordSync: Bool?
        let lyricsfile: String?
    }
}
