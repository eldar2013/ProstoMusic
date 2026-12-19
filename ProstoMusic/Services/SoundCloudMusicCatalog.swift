import Foundation

/// SoundCloud public web catalogue adapter. It reads the client identifier used by
/// SoundCloud's own public website. This is an unofficial integration and can stop
/// working if SoundCloud changes its website/API or regional availability.
struct SoundCloudMusicCatalog {
    private let apiRoot = URL(string: "https://api-v2.soundcloud.com")!
    private let webRoots = ["https://m.soundcloud.com/", "https://soundcloud.com/"]
    private static let clientIDKey = "ProstoMusic.SoundCloud.clientID"
    private static var cachedClientID: String?
    private static var resolvedURLs: [String: (date: Date, url: URL)] = [:]
    private static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 Version/17.0 Mobile/15E148 Safari/604.1"

    func refreshedTrack(_ track: Track) async throws -> Track? {
        try await refreshedTrack(track, requireProgressive: false)
    }

    func refreshedDownloadTrack(_ track: Track) async throws -> Track? {
        if let progressive = try? await refreshedTrack(track, requireProgressive: true) {
            return progressive
        }
        // If SoundCloud exposes only HLS, keep that URL so AVFoundation can
        // attempt a native offline asset download instead of rejecting it here.
        return try await refreshedTrack(track, requireProgressive: false)
    }

    private func refreshedTrack(_ track: Track, requireProgressive: Bool) async throws -> Track? {
        guard track.id.hasPrefix("soundcloud:") else { return nil }
        var components = URLComponents(url: apiRoot.appendingPathComponent("resolve"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "url", value: track.sourceURL.absoluteString),
            URLQueryItem(name: "client_id", value: try await clientID())
        ]
        let record = try await getJSON(components.url!)
        let key = String(track.id.dropFirst("soundcloud:".count))
        Self.resolvedURLs.removeValue(forKey: key)
        return try await makeTrack(record, requireProgressive: requireProgressive)
    }

    func featuredTracks() async throws -> [Track] {
        let id = try await clientID()
        // Pick a different public chart on each catalog refresh instead of
        // repeatedly showing only the global all-music chart.
        let genres = [
            "soundcloud:genres:all-music", "soundcloud:genres:pop",
            "soundcloud:genres:electronic", "soundcloud:genres:hiphoprap",
            "soundcloud:genres:rock", "soundcloud:genres:alternativerock",
            "soundcloud:genres:ambient", "soundcloud:genres:classical",
            "soundcloud:genres:country", "soundcloud:genres:danceedm",
            "soundcloud:genres:house", "soundcloud:genres:jazzblues",
            "soundcloud:genres:latin", "soundcloud:genres:metal",
            "soundcloud:genres:reggae", "soundcloud:genres:techno",
            "soundcloud:genres:trance", "soundcloud:genres:world"
        ]
        var components = URLComponents(url: apiRoot.appendingPathComponent("charts"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "kind", value: "trending"),
            URLQueryItem(name: "genre", value: genres.randomElement() ?? "soundcloud:genres:all-music"),
            URLQueryItem(name: "limit", value: "50"),
            URLQueryItem(name: "client_id", value: id)
        ]
        let json = try await getJSON(components.url!)
        let collection = json["collection"] as? [[String: Any]] ?? []
        let records = collection.compactMap { $0["track"] as? [String: Any] }
        return await playableTracks(from: records.shuffled())
    }

    func searchTracks(query: String) async throws -> [Track] {
        let id = try await clientID()
        var components = URLComponents(url: apiRoot.appendingPathComponent("search").appendingPathComponent("tracks"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "limit", value: "30"),
            URLQueryItem(name: "offset", value: "0"),
            URLQueryItem(name: "client_id", value: id)
        ]
        let json = try await getJSON(components.url!)
        let records = json["collection"] as? [[String: Any]] ?? []
        return await playableTracks(from: records)
    }

    private func playableTracks(from records: [[String: Any]]) async -> [Track] {
        await withTaskGroup(of: Track?.self, returning: [Track].self) { group in
            for record in records.prefix(18) {
                group.addTask { try? await makeTrack(record) }
            }
            var result: [Track] = []
            for await track in group {
                if let track { result.append(track) }
            }
            return result
        }
    }

    private func makeTrack(_ record: [String: Any], requireProgressive: Bool = false) async throws -> Track? {
        guard let idValue = record["id"] else { return nil }
        let id = String(describing: idValue)
        guard !id.isEmpty,
              let title = record["title"] as? String, !title.isEmpty,
              let user = record["user"] as? [String: Any],
              record["streamable"] as? Bool != false,
              record["policy"] as? String != "BLOCK",
              record["policy"] as? String != "SNIP" else { return nil }

        let duration = (record["full_duration"] as? Double ?? record["duration"] as? Double ?? 0) / 1000
        guard duration >= 5 else { return nil }
        let transcodings = ((record["media"] as? [String: Any])?["transcodings"] as? [[String: Any]]) ?? []
        let candidates = transcodings.filter { item in
            guard let format = item["format"] as? [String: Any],
                  let protocolName = format["protocol"] as? String else { return false }
            let supportedForPlayback = ["progressive", "hls"].contains(protocolName.lowercased())
            let supportedForDownload = protocolName.lowercased() == "progressive"
            return (requireProgressive ? supportedForDownload : supportedForPlayback)
                && (item["url"] as? String)?.hasPrefix("https://") == true
                && item["snipped"] as? Bool != true
        }.sorted { lhs, rhs in
            let l = ((lhs["format"] as? [String: Any])?["protocol"] as? String) == "progressive"
            let r = ((rhs["format"] as? [String: Any])?["protocol"] as? String) == "progressive"
            return l && !r
        }
        guard let selected = candidates.first, let endpoint = selected["url"] as? String else { return nil }
        let streamURL = try await resolve(endpoint: endpoint, trackAuthorization: record["track_authorization"] as? String, cacheKey: id)

        let rawArtwork = (record["artwork_url"] as? String) ?? (user["avatar_url"] as? String)
        let artwork = rawArtwork.flatMap { value -> URL? in
            let large = value.replacingOccurrences(of: "-large.", with: "-t500x500.")
            return URL(string: large.replacingOccurrences(of: "http://", with: "https://"))
        }
        let artist = (user["username"] as? String) ?? (user["full_name"] as? String) ?? "SoundCloud"
        let permalink = record["permalink_url"] as? String
        let source = permalink.flatMap(URL.init(string:)) ?? URL(string: "https://soundcloud.com")!
        return Track(
            id: "soundcloud:\(id)",
            title: title,
            artist: artist,
            album: (record["genre"] as? String) ?? "SoundCloud",
            duration: duration,
            streamURL: streamURL,
            artworkURL: artwork,
            licenseURL: "https://soundcloud.com/terms-of-use",
            sourceURL: source
        )
    }

    private func resolve(endpoint: String, trackAuthorization: String?, cacheKey: String, forceRefresh: Bool = false) async throws -> URL {
        if !forceRefresh, let cached = Self.resolvedURLs[cacheKey],
           Date().timeIntervalSince(cached.date) < 65 {
            return cached.url
        }
        guard var components = URLComponents(string: endpoint) else { throw SoundCloudError.invalidURL }
        var items = components.queryItems ?? []
        items.append(URLQueryItem(name: "client_id", value: try await clientID()))
        if let trackAuthorization, !trackAuthorization.isEmpty {
            items.append(URLQueryItem(name: "track_authorization", value: trackAuthorization))
        }
        components.queryItems = items
        let json = try await getJSON(components.url!)
        guard let raw = json["url"] as? String, let url = URL(string: raw), url.scheme == "https" else {
            throw SoundCloudError.invalidStream
        }
        Self.resolvedURLs[cacheKey] = (Date(), url)
        if Self.resolvedURLs.count > 120 { Self.resolvedURLs.removeValue(forKey: Self.resolvedURLs.keys.first!) }
        return url
    }

    private func clientID(forceRefresh: Bool = false) async throws -> String {
        if forceRefresh {
            Self.cachedClientID = nil
            UserDefaults.standard.removeObject(forKey: Self.clientIDKey)
        }
        if let cached = Self.cachedClientID { return cached }
        if !forceRefresh, let saved = UserDefaults.standard.string(forKey: Self.clientIDKey), !saved.isEmpty {
            Self.cachedClientID = saved
            return saved
        }
        let patterns = [
            #"["']clientId["']\s*:\s*["']([A-Za-z0-9_-]{20,})["']"#,
            #"client_id%3D([A-Za-z0-9_-]{20,})"#,
            #"client_id=([A-Za-z0-9_-]{20,})"#
        ]
        for page in webRoots {
            guard let url = URL(string: page) else { continue }
            do {
                var request = URLRequest(url: url)
                request.timeoutInterval = 10
                request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
                let (data, response) = try await URLSession.shared.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200,
                      let html = String(data: data, encoding: .utf8) else { continue }
                for pattern in patterns {
                    if let range = html.range(of: pattern, options: .regularExpression) {
                        let match = String(html[range])
                        if let capture = match.range(of: #"([A-Za-z0-9_-]{20,})"#, options: .regularExpression) {
                            let value = String(match[capture])
                            Self.cachedClientID = value
                            UserDefaults.standard.set(value, forKey: Self.clientIDKey)
                            return value
                        }
                    }
                }
            } catch { continue }
        }
        throw SoundCloudError.clientIDUnavailable
    }

    private func getJSON(_ url: URL, retryingAuth: Bool = true) async throws -> [String: Any] {
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json, */*", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            if retryingAuth, let http = response as? HTTPURLResponse, [401, 403].contains(http.statusCode) {
                let freshID = try await clientID(forceRefresh: true)
                guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
                    throw SoundCloudError.http(http.statusCode)
                }
                var items = components.queryItems ?? []
                items.removeAll { $0.name == "client_id" }
                items.append(URLQueryItem(name: "client_id", value: freshID))
                components.queryItems = items
                return try await getJSON(components.url!, retryingAuth: false)
            }
            throw SoundCloudError.http((response as? HTTPURLResponse)?.statusCode ?? -1)
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SoundCloudError.invalidResponse
        }
        return json
    }

    private enum SoundCloudError: Error {
        case clientIDUnavailable
        case invalidURL
        case invalidStream
        case invalidResponse
        case http(Int)
    }
}
