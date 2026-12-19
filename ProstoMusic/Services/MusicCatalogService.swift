import Foundation

protocol MusicCatalogProviding {
    func featuredTracks() async throws -> [Track]
    func searchTracks(query: String) async throws -> [Track]
    func randomTrack(from tracks: [Track]) -> Track?
}

/// Combines public catalogs. A failure in one source does not disable the others.
struct FreeMusicCatalog: MusicCatalogProviding {
    private let soundcloud = SoundCloudMusicCatalog()
    private let audius = AudiusMusicCatalog()
    private let archive = InternetArchiveMusicCatalog()

    func featuredTracks() async throws -> [Track] {
        async let soundcloudTracks = try? soundcloud.featuredTracks()
        async let audiusTracks = try? audius.featuredTracks()
        async let archiveTracks = try? archive.featuredTracks()
        return Self.merge((await soundcloudTracks) ?? [], (await audiusTracks) ?? [], (await archiveTracks) ?? []).shuffled()
    }

    func searchTracks(query: String) async throws -> [Track] {
        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return try await featuredTracks() }
        async let soundcloudTracks = try? soundcloud.searchTracks(query: cleaned)
        async let audiusTracks = try? audius.searchTracks(query: cleaned)
        async let archiveTracks = try? archive.searchTracks(query: cleaned)
        return Self.merge((await soundcloudTracks) ?? [], (await audiusTracks) ?? [], (await archiveTracks) ?? [])
    }

    func randomTrack(from tracks: [Track]) -> Track? {
        tracks.randomElement()
    }

    func refreshedTrack(_ track: Track) async -> Track? {
        guard track.id.hasPrefix("soundcloud:") else { return nil }
        return try? await soundcloud.refreshedTrack(track)
    }

    /// Refreshes the SoundCloud URL. Progressive files use the regular downloader;
    /// HLS playlists are passed to AVAssetDownloadURLSession for a native .movpkg.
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

/// Audius read-only API integration. The API supports public catalog search and streaming.
/// No user account or paid subscription is required for these read-only requests.
struct AudiusMusicCatalog {
    private let apiRoot = URL(string: "https://api.audius.co/v1")!

    func featuredTracks() async throws -> [Track] {
        // Vary both the trending window and offset so launches don't repeat
        // the same first page of the weekly chart.
        let window = ["day", "week", "month"].randomElement() ?? "week"
        let offset = Int.random(in: 0...72)
        return try await fetch(path: "tracks/trending", queryItems: [
            URLQueryItem(name: "time", value: window),
            URLQueryItem(name: "limit", value: "50"),
            URLQueryItem(name: "offset", value: String(offset))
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
        var components = URLComponents(url: path.split(separator: "/").reduce(apiRoot) { $0.appendingPathComponent(String($1)) }, resolvingAgainstBaseURL: false)!
        components.queryItems = queryItems
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 12
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw CatalogError.server
        }

        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let records = root?["data"] as? [[String: Any]] ?? []
        return records.compactMap(makeTrack)
    }

    private func makeTrack(_ record: [String: Any]) -> Track? {
        guard let idValue = record["id"] else { return nil }
        let trackID = String(describing: idValue)
        guard !trackID.isEmpty,
              Self.isStreamable(record["is_streamable"]),
              let title = record["title"] as? String else { return nil }

        let user = record["user"] as? [String: Any]
        let artist = (user?["name"] as? String)
            ?? (user?["handle"] as? String)
            ?? "Audius artist"
        let duration = (record["duration"] as? Double)
            ?? (record["duration"] as? Int).map(Double.init)
            ?? 0

        var streamComponents = URLComponents(url: apiRoot.appendingPathComponent("tracks").appendingPathComponent(trackID).appendingPathComponent("stream"), resolvingAgainstBaseURL: false)!
        streamComponents.queryItems = [URLQueryItem(name: "app_name", value: "ProstoMusic")]
        guard let streamURL = streamComponents.url else { return nil }

        let artworkURL = Self.artworkURL(from: record["artwork"])
            ?? Self.artworkURL(from: user?["profile_picture"])
        let permalink = record["permalink"] as? String
        let sourceURL = permalink.flatMap(URL.init(string:))
            ?? URL(string: "https://audius.co")!

        return Track(
            id: "audius:\(trackID)",
            title: title,
            artist: artist,
            album: "Audius",
            duration: duration,
            streamURL: streamURL,
            artworkURL: artworkURL,
            licenseURL: "https://audius.co",
            sourceURL: sourceURL
        )
    }

    private static func isStreamable(_ value: Any?) -> Bool {
        if let value = value as? Bool { return value }
        if let value = value as? String {
            return !["false", "0", "no"].contains(value.lowercased())
        }
        if let value = value as? Int { return value != 0 }
        return true
    }

    private static func artworkURL(from value: Any?) -> URL? {
        let candidates: [String]
        if let url = value as? String {
            candidates = [url]
        } else if let artwork = value as? [String: Any] {
            candidates = ["_1000x1000", "original", "_480x480", "large", "_150x150", "small", "url"]
                .compactMap { artwork[$0] as? String }
        } else {
            return nil
        }
        for candidate in candidates {
            guard var components = URLComponents(string: candidate) else { continue }
            if components.scheme == "http" { components.scheme = "https" }
            if let url = components.url, url.scheme == "https" { return url }
        }
        return nil
    }

    private enum CatalogError: Error {
        case server
    }
}

/// Free Internet Archive catalog. Only records explicitly marked CC0 or CC BY 4.0
/// are included in this source's results.
struct InternetArchiveMusicCatalog: MusicCatalogProviding {
    private let baseURL = URL(string: "https://archive.org")!

    func featuredTracks() async throws -> [Track] {
        try await fetchTracks(query: "mediatype:audio AND (licenseurl:*creativecommons.org/publicdomain/zero/1.0* OR licenseurl:*creativecommons.org/licenses/by/4.0*)")
    }

    func searchTracks(query: String) async throws -> [Track] {
        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return try await featuredTracks() }
        let escaped = cleaned.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return try await fetchTracks(
            query: "mediatype:audio AND (licenseurl:*creativecommons.org/publicdomain/zero/1.0* OR licenseurl:*creativecommons.org/licenses/by/4.0*) AND (title:\"\(escaped)\" OR creator:\"\(escaped)\" OR subject:\"\(escaped)\")"
        )
    }

    func randomTrack(from tracks: [Track]) -> Track? {
        tracks.randomElement()
    }

    private func fetchTracks(query: String) async throws -> [Track] {
        var components = URLComponents(url: baseURL.appendingPathComponent("advancedsearch.php"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "fl[]", value: "identifier"),
            URLQueryItem(name: "fl[]", value: "title"),
            URLQueryItem(name: "fl[]", value: "creator"),
            URLQueryItem(name: "fl[]", value: "licenseurl"),
            URLQueryItem(name: "rows", value: "16"),
            URLQueryItem(name: "page", value: String(Int.random(in: 1...8))),
            URLQueryItem(name: "output", value: "json")
        ]
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 15
        request.cachePolicy = .returnCacheDataElseLoad
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw CatalogError.server
        }
        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let responseObject = root?["response"] as? [String: Any]
        let docs = responseObject?["docs"] as? [[String: Any]] ?? []

        return await withTaskGroup(of: Track?.self, returning: [Track].self) { group in
            for doc in docs.prefix(12) {
                guard let identifier = doc["identifier"] as? String else { continue }
                group.addTask {
                    try? await self.loadTrack(identifier: identifier, searchDocument: doc)
                }
            }

            var tracks: [Track] = []
            for await track in group {
                if let track { tracks.append(track) }
            }
            return tracks.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        }
    }

    private func loadTrack(identifier: String, searchDocument: [String: Any]) async throws -> Track? {
        let metadataURL = baseURL.appendingPathComponent("metadata").appendingPathComponent(identifier)
        var metadataRequest = URLRequest(url: metadataURL)
        metadataRequest.timeoutInterval = 12
        let (data, response) = try await URLSession.shared.data(for: metadataRequest)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let metadata = root["metadata"] as? [String: Any],
              let files = root["files"] as? [[String: Any]] else { return nil }

        let license = (metadata["licenseurl"] as? String)
            ?? (searchDocument["licenseurl"] as? String)
            ?? ""
        let allowed = license.contains("creativecommons.org/publicdomain/zero/1.0")
            || license.contains("creativecommons.org/licenses/by/4.0")
        guard allowed else { return nil }

        let playable = files.first { file in
            guard let name = file["name"] as? String,
                  name.lowercased().hasSuffix(".mp3"),
                  file["private"] == nil else { return false }
            let format = (file["format"] as? String ?? "").lowercased()
            return format.contains("mp3")
        }
        guard let file = playable, let filename = file["name"] as? String else { return nil }

        let duration = Double(file["length"] as? String ?? "") ?? 0
        guard duration > 15 else { return nil }

        var streamComponents = URLComponents()
        streamComponents.scheme = "https"
        streamComponents.host = "archive.org"
        streamComponents.path = "/download/\(identifier)/\(filename)"
        guard let streamURL = streamComponents.url else { return nil }

        let title = Self.stringValue(metadata["title"]) ?? Self.stringValue(searchDocument["title"]) ?? "Без названия"
        let creator = Self.stringValue(metadata["creator"]) ?? Self.stringValue(searchDocument["creator"]) ?? "Неизвестный исполнитель"
        let album = Self.stringValue(metadata["album"]) ?? ""
        let imageFile = files.first { file in
            guard let name = file["name"] as? String else { return false }
            let lower = name.lowercased()
            return ["jpg", "jpeg", "png", "webp"].contains(where: { lower.hasSuffix("." + $0) })
                && file["private"] == nil
        }
        let artworkURL: URL? = {
            guard let imageName = imageFile?["name"] as? String else {
                return URL(string: "https://archive.org/services/img/\(identifier)")
            }
            var components = URLComponents()
            components.scheme = "https"
            components.host = "archive.org"
            components.path = "/download/\(identifier)/\(imageName)"
            return components.url
        }()
        let sourceURL = baseURL.appendingPathComponent("details").appendingPathComponent(identifier)

        return Track(
            id: identifier,
            title: title,
            artist: creator,
            album: album,
            duration: duration,
            streamURL: streamURL,
            artworkURL: artworkURL,
            licenseURL: license,
            sourceURL: sourceURL
        )
    }

    private static func stringValue(_ value: Any?) -> String? {
        if let string = value as? String, !string.isEmpty { return string }
        if let values = value as? [String], let first = values.first { return first }
        return nil
    }

    private enum CatalogError: Error {
        case server
    }
}
