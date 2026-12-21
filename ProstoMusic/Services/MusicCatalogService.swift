import Foundation

/// One immutable preference per catalog load, including concurrent requests.
struct PMRegion: Equatable, Sendable {
    static let tags = ["en-US", "en-GB", "ru-RU", "kk-KZ", "de-DE", "fr-FR",
                       "tr-TR", "ja-JP", "ko-KR", "pt-BR", "uk-UA", "pl-PL"]
    let tag: String?
    init(tag: String? = nil) {
        self.tag = tag.flatMap { Self.tags.contains($0) ? $0 : nil }
    }
    var country: String? { tag.map { String($0.suffix(2)) } }
    static func title(_ tag: String) -> String {
        let code = String(tag.suffix(2))
        return Locale(identifier: "ru").localizedString(forRegionCode: code) ?? code
    }
    func apply(to request: inout URLRequest) {
        guard let tag else { return }
        request.setValue(tag, forHTTPHeaderField: "Accept-Language")
        request.cachePolicy = .reloadIgnoringLocalCacheData
    }
}

protocol MusicCatalogProviding {
    func featuredTracks() async throws -> [Track]
    func searchTracks(query: String) async throws -> [Track]
    func randomTrack(from tracks: [Track]) -> Track?
}

struct FreeMusicCatalog: MusicCatalogProviding {
    private let soundcloud: SoundCloudMusicCatalog
    private let audius: AudiusMusicCatalog
    private let archive: InternetArchiveMusicCatalog
    private let region: PMRegion

    init(region: PMRegion = PMRegion()) {
        self.region = region
        soundcloud = SoundCloudMusicCatalog(region: region)
        audius = AudiusMusicCatalog(region: region)
        archive = InternetArchiveMusicCatalog(region: region)
    }

    func featuredTracks() async throws -> [Track] {
        async let sc = try? soundcloud.featuredTracks()
        async let au = try? audius.featuredTracks()
        async let ia = try? archive.featuredTracks()
        let first = (await sc) ?? []
        let rest = Self.merge((await au) ?? [], (await ia) ?? [])
        try Task.checkCancellation()
        // Preserve the order of region-ranked results when interleaving sources.
        if region.country != nil {
            var mix = rest.shuffled()
            for (i, item) in first.enumerated() { mix.insert(item, at: min(i * 3, mix.count)) }
            return Self.merge(mix)
        }
        return Self.merge(first, rest).shuffled()
    }

    func searchTracks(query: String) async throws -> [Track] {
        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return try await featuredTracks() }
        async let sc = try? soundcloud.searchTracks(query: cleaned)
        async let au = try? audius.searchTracks(query: cleaned)
        async let ia = try? archive.searchTracks(query: cleaned)
        let result = Self.merge((await sc) ?? [], (await au) ?? [], (await ia) ?? [])
        try Task.checkCancellation()
        return result
    }
    func randomTrack(from tracks: [Track]) -> Track? { tracks.randomElement() }
    func refreshedTrack(_ track: Track) async -> Track? {
        guard track.id.hasPrefix("soundcloud:") else { return nil }
        return try? await soundcloud.refreshedTrack(track)
    }
    func downloadableTrack(_ track: Track) async throws -> Track {
        guard track.id.hasPrefix("soundcloud:") else { return track }
        guard let fresh = try await soundcloud.refreshedDownloadTrack(track) else {
            throw MusicCatalogDownloadError.offlineStreamUnavailable
        }
        return fresh
    }
    private static func merge(_ lists: [Track]...) -> [Track] {
        var seen = Set<String>()
        return lists.flatMap { $0 }.filter { seen.insert($0.id).inserted }
    }
}

enum MusicCatalogDownloadError: LocalizedError {
    case offlineStreamUnavailable
    var errorDescription: String? {
        "SoundCloud не предоставил доступный поток для офлайн-загрузки."
    }
}

struct AudiusMusicCatalog {
    private let apiRoot = URL(string: "https://api.audius.co/v1")!
    let region: PMRegion
    init(region: PMRegion = PMRegion()) { self.region = region }

    func featuredTracks() async throws -> [Track] {
        let window = ["day", "week", "month"].randomElement() ?? "week"
        return try await fetch(path: "tracks/trending", queryItems: [
            URLQueryItem(name: "time", value: window),
            URLQueryItem(name: "limit", value: "50"),
            URLQueryItem(name: "offset", value: String(Int.random(in: 0...72)))
        ]).shuffled()
    }
    func searchTracks(query: String) async throws -> [Track] {
        try await fetch(path: "tracks/search", queryItems: [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "limit", value: "24"),
            URLQueryItem(name: "sort_method", value: "relevant")
        ])
    }
    private func fetch(path: String, queryItems: [URLQueryItem]) async throws -> [Track] {
        let url = path.split(separator: "/").reduce(apiRoot) { $0.appendingPathComponent(String($1)) }
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        components.queryItems = queryItems
        guard let target = components.url else { throw URLError(.badURL) }
        var request = URLRequest(url: target)
        request.timeoutInterval = 12
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        region.apply(to: &request)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let records = root?["data"] as? [[String: Any]] ?? []
        return records.compactMap(makeTrack)
    }
    private func makeTrack(_ record: [String: Any]) -> Track? {
        guard let idValue = record["id"] else { return nil }
        let trackID = String(describing: idValue)
        guard !trackID.isEmpty, Self.isStreamable(record["is_streamable"]),
              let title = record["title"] as? String else { return nil }
        let user = record["user"] as? [String: Any]
        let artist = (user?["name"] as? String) ?? (user?["handle"] as? String) ?? "Audius artist"
        let duration = (record["duration"] as? Double) ?? (record["duration"] as? Int).map(Double.init) ?? 0
        let url = apiRoot.appendingPathComponent("tracks").appendingPathComponent(trackID).appendingPathComponent("stream")
        var stream = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        stream.queryItems = [URLQueryItem(name: "app_name", value: "ProstoMusic")]
        guard let streamURL = stream.url else { return nil }
        let artwork = Self.artworkURL(from: record["artwork"]) ?? Self.artworkURL(from: user?["profile_picture"])
        let source = (record["permalink"] as? String).flatMap(URL.init(string:)) ?? URL(string: "https://audius.co")!
        return Track(id: "audius:\(trackID)", title: title, artist: artist, album: "Audius",
                     duration: duration, streamURL: streamURL, artworkURL: artwork,
                     licenseURL: "https://audius.co", sourceURL: source)
    }
    private static func isStreamable(_ value: Any?) -> Bool {
        if let value = value as? Bool { return value }
        if let value = value as? String { return !["false", "0", "no"].contains(value.lowercased()) }
        if let value = value as? Int { return value != 0 }
        return true
    }
    private static func artworkURL(from value: Any?) -> URL? {
        let candidates: [String]
        if let url = value as? String { candidates = [url] }
        else if let artwork = value as? [String: Any] {
            candidates = ["_1000x1000", "original", "_480x480", "large", "_150x150", "small", "url"]
                .compactMap { artwork[$0] as? String }
        } else { return nil }
        for candidate in candidates {
            guard var components = URLComponents(string: candidate) else { continue }
            if components.scheme == "http" { components.scheme = "https" }
            if let url = components.url, url.scheme == "https" { return url }
        }
        return nil
    }
}

struct InternetArchiveMusicCatalog: MusicCatalogProviding {
    private let baseURL = URL(string: "https://archive.org")!
    private let filter = "mediatype:audio AND (licenseurl:*creativecommons.org/publicdomain/zero/1.0* OR licenseurl:*creativecommons.org/licenses/by/4.0*)"
    let region: PMRegion
    init(region: PMRegion = PMRegion()) { self.region = region }

    func featuredTracks() async throws -> [Track] { try await fetchTracks(query: filter) }
    func searchTracks(query: String) async throws -> [Track] {
        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return try await featuredTracks() }
        let escaped = cleaned.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return try await fetchTracks(query: filter + " AND (title:\"\(escaped)\" OR creator:\"\(escaped)\" OR subject:\"\(escaped)\")")
    }
    func randomTrack(from tracks: [Track]) -> Track? { tracks.randomElement() }
    private func fetchTracks(query: String) async throws -> [Track] {
        var components = URLComponents(url: baseURL.appendingPathComponent("advancedsearch.php"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "fl[]", value: "identifier"),
            URLQueryItem(name: "fl[]", value: "title"),
            URLQueryItem(name: "fl[]", value: "creator"),
            URLQueryItem(name: "fl[]", value: "licenseurl"),
            URLQueryItem(name: "rows", value: "16"),
            URLQueryItem(name: "page", value: query == filter ? String(Int.random(in: 1...8)) : "1"),
            URLQueryItem(name: "output", value: "json")
        ]
        guard let target = components.url else { throw URLError(.badURL) }
        var request = URLRequest(url: target)
        request.timeoutInterval = 15
        request.cachePolicy = .returnCacheDataElseLoad
        region.apply(to: &request)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let responseObject = root?["response"] as? [String: Any]
        let docs = responseObject?["docs"] as? [[String: Any]] ?? []
        return await withTaskGroup(of: Track?.self, returning: [Track].self) { group in
            for doc in docs.prefix(12) {
                guard let identifier = doc["identifier"] as? String else { continue }
                group.addTask { try? await self.loadTrack(identifier: identifier, searchDocument: doc) }
            }
            var tracks: [Track] = []
            for await track in group { if let track { tracks.append(track) } }
            return tracks.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        }
    }
    private func loadTrack(identifier: String, searchDocument: [String: Any]) async throws -> Track? {
        let metadataURL = baseURL.appendingPathComponent("metadata").appendingPathComponent(identifier)
        var request = URLRequest(url: metadataURL)
        request.timeoutInterval = 12
        region.apply(to: &request)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let metadata = root["metadata"] as? [String: Any],
              let files = root["files"] as? [[String: Any]] else { return nil }
        let license = (metadata["licenseurl"] as? String) ?? (searchDocument["licenseurl"] as? String) ?? ""
        guard license.contains("creativecommons.org/publicdomain/zero/1.0") || license.contains("creativecommons.org/licenses/by/4.0") else { return nil }
        let playable = files.first { file in
            guard let name = file["name"] as? String, name.lowercased().hasSuffix(".mp3"),
                  file["private"] == nil else { return false }
            return (file["format"] as? String ?? "").lowercased().contains("mp3")
        }
        guard let file = playable, let filename = file["name"] as? String else { return nil }
        let duration = Double(file["length"] as? String ?? "") ?? 0
        guard duration > 15 else { return nil }
        func downloadURL(_ name: String) -> URL? {
            var parts = URLComponents()
            parts.scheme = "https"
            parts.host = "archive.org"
            parts.path = "/download/\(identifier)/\(name)"
            return parts.url
        }
        guard let stream = downloadURL(filename) else { return nil }
        let title = Self.stringValue(metadata["title"]) ?? Self.stringValue(searchDocument["title"]) ?? "Без названия"
        let creator = Self.stringValue(metadata["creator"]) ?? Self.stringValue(searchDocument["creator"]) ?? "Неизвестный исполнитель"
        let album = Self.stringValue(metadata["album"]) ?? ""
        let image = files.first { file in
            guard let name = file["name"] as? String, file["private"] == nil else { return false }
            return ["jpg", "jpeg", "png", "webp"].contains { name.lowercased().hasSuffix("." + $0) }
        }
        let artwork = (image?["name"] as? String).flatMap(downloadURL) ?? URL(string: "https://archive.org/services/img/\(identifier)")
        return Track(id: identifier, title: title, artist: creator, album: album, duration: duration,
                     streamURL: stream, artworkURL: artwork, licenseURL: license,
                     sourceURL: baseURL.appendingPathComponent("details").appendingPathComponent(identifier))
    }
    private static func stringValue(_ value: Any?) -> String? {
        if let string = value as? String, !string.isEmpty { return string }
        if let values = value as? [String], let first = values.first { return first }
        return nil
    }
}

