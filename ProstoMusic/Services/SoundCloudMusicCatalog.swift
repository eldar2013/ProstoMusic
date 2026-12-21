import Foundation

/// Keep concurrent search / chart tasks from mutating a shared dictionary at once.
private actor PMStreamCache {
    private var entries: [String: (date: Date, url: URL)] = [:]
    func get(_ key: String) -> URL? {
        guard let item = entries[key], Date().timeIntervalSince(item.date) < 65 else { return nil }
        return item.url
    }
    func put(_ url: URL, for key: String) {
        entries[key] = (Date(), url)
        if entries.count > 120, let first = entries.keys.first { entries.removeValue(forKey: first) }
    }
}

/// Existing unofficial public catalogue adapter. Availability depends on SoundCloud.
struct SoundCloudMusicCatalog {
    private let apiRoot = URL(string: "https://api-v2.soundcloud.com")!
    private let webRoots = ["https://m.soundcloud.com/", "https://soundcloud.com/"]
    private static let clientIDKey = "ProstoMusic.SoundCloud.clientID"
    private static let streams = PMStreamCache()
    private static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 Version/17.0 Mobile/15E148 Safari/604.1"
    let region: PMRegion
    init(region: PMRegion = PMRegion()) { self.region = region }

    func refreshedTrack(_ track: Track) async throws -> Track? {
        try await refreshedTrack(track, requireProgressive: false)
    }
    func refreshedDownloadTrack(_ track: Track) async throws -> Track? {
        if let progressive = try? await refreshedTrack(track, requireProgressive: true) { return progressive }
        return try await refreshedTrack(track, requireProgressive: false)
    }
    private func refreshedTrack(_ track: Track, requireProgressive: Bool) async throws -> Track? {
        guard track.id.hasPrefix("soundcloud:") else { return nil }
        var components = URLComponents(url: apiRoot.appendingPathComponent("resolve"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "url", value: track.sourceURL.absoluteString),
                                 URLQueryItem(name: "client_id", value: try await clientID())]
        guard let url = components.url else { throw SoundCloudError.invalidURL }
        let record = try await getJSON(url)
        return try await makeTrack(record, requireProgressive: requireProgressive, forceRefresh: true)
    }
    func featuredTracks() async throws -> [Track] {
        let id = try await clientID()
        let genres = ["all-music", "pop", "electronic", "hiphoprap", "rock", "alternativerock",
                      "ambient", "classical", "country", "danceedm", "house", "jazzblues", "latin",
                      "metal", "reggae", "techno", "trance", "world"]
        var components = URLComponents(url: apiRoot.appendingPathComponent("charts"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "kind", value: "trending"),
            URLQueryItem(name: "genre", value: "soundcloud:genres:" + (genres.randomElement() ?? "all-music")),
            URLQueryItem(name: "limit", value: "50"), URLQueryItem(name: "client_id", value: id)
        ]
        guard let url = components.url else { throw SoundCloudError.invalidURL }
        let json = try await getJSON(url)
        let collection = json["collection"] as? [[String: Any]] ?? []
        let records = collection.compactMap { $0["track"] as? [String: Any] }
        return await playableTracks(from: records.shuffled())
    }
    func searchTracks(query: String) async throws -> [Track] {
        let id = try await clientID()
        let target = apiRoot.appendingPathComponent("search").appendingPathComponent("tracks")
        var components = URLComponents(url: target, resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "limit", value: "30"),
                                 URLQueryItem(name: "offset", value: "0"), URLQueryItem(name: "client_id", value: id)]
        guard let url = components.url else { throw SoundCloudError.invalidURL }
        let json = try await getJSON(url)
        return await playableTracks(from: json["collection"] as? [[String: Any]] ?? [])
    }
    private func playableTracks(from records: [[String: Any]]) async -> [Track] {
        var ranked = records
        // This is a local preference, not a claim about the listener's location.
        if let country = region.country {
            func matches(_ record: [String: Any]) -> Bool {
                let user = record["user"] as? [String: Any]
                return (user?["country_code"] as? String)?.uppercased() == country
            }
            ranked = records.filter(matches) + records.filter { !matches($0) }
        }
        return await withTaskGroup(of: (Int, Track?).self, returning: [Track].self) { group in
            for (index, record) in ranked.prefix(18).enumerated() {
                group.addTask { (index, try? await self.makeTrack(record)) }
            }
            var ordered = [Track?](repeating: nil, count: min(18, ranked.count))
            for await (index, track) in group { ordered[index] = track }
            return ordered.compactMap { $0 }
        }
    }
    private func makeTrack(_ record: [String: Any], requireProgressive: Bool = false, forceRefresh: Bool = false) async throws -> Track? {
        guard let idValue = record["id"] else { return nil }
        let id = String(describing: idValue)
        guard !id.isEmpty, let title = record["title"] as? String, !title.isEmpty,
              let user = record["user"] as? [String: Any], record["streamable"] as? Bool != false,
              record["policy"] as? String != "BLOCK", record["policy"] as? String != "SNIP" else { return nil }
        let duration = (record["full_duration"] as? Double ?? record["duration"] as? Double ?? 0) / 1000
        guard duration >= 5 else { return nil }
        let transcodings = ((record["media"] as? [String: Any])?["transcodings"] as? [[String: Any]]) ?? []
        let candidates = transcodings.filter { item in
            guard let format = item["format"] as? [String: Any], let name = format["protocol"] as? String else { return false }
            let supported = name.lowercased() == "progressive" || (!requireProgressive && name.lowercased() == "hls")
            return supported && (item["url"] as? String)?.hasPrefix("https://") == true && item["snipped"] as? Bool != true
        }.sorted { lhs, rhs in
            let l = ((lhs["format"] as? [String: Any])?["protocol"] as? String) == "progressive"
            let r = ((rhs["format"] as? [String: Any])?["protocol"] as? String) == "progressive"
            return l && !r
        }
        guard let selected = candidates.first, let endpoint = selected["url"] as? String else { return nil }
        let key = (region.tag ?? "auto") + ":" + id + ":" + endpoint
        let stream = try await resolve(endpoint: endpoint, trackAuthorization: record["track_authorization"] as? String,
                                       cacheKey: key, forceRefresh: forceRefresh)
        let rawArtwork = (record["artwork_url"] as? String) ?? (user["avatar_url"] as? String)
        let artwork = rawArtwork.flatMap { value -> URL? in
            let large = value.replacingOccurrences(of: "-large.", with: "-t500x500.")
            return URL(string: large.replacingOccurrences(of: "http://", with: "https://"))
        }
        let artist = (user["username"] as? String) ?? (user["full_name"] as? String) ?? "SoundCloud"
        let source = (record["permalink_url"] as? String).flatMap(URL.init(string:)) ?? URL(string: "https://soundcloud.com")!
        return Track(id: "soundcloud:\(id)", title: title, artist: artist, album: (record["genre"] as? String) ?? "SoundCloud",
                     duration: duration, streamURL: stream, artworkURL: artwork,
                     licenseURL: "https://soundcloud.com/terms-of-use", sourceURL: source)
    }
    private func resolve(endpoint: String, trackAuthorization: String?, cacheKey: String, forceRefresh: Bool) async throws -> URL {
        if !forceRefresh, let cached = await Self.streams.get(cacheKey) { return cached }
        guard var components = URLComponents(string: endpoint) else { throw SoundCloudError.invalidURL }
        var items = components.queryItems ?? []
        items.append(URLQueryItem(name: "client_id", value: try await clientID()))
        if let trackAuthorization, !trackAuthorization.isEmpty {
            items.append(URLQueryItem(name: "track_authorization", value: trackAuthorization))
        }
        components.queryItems = items
        guard let target = components.url else { throw SoundCloudError.invalidURL }
        let json = try await getJSON(target)
        guard let raw = json["url"] as? String, let url = URL(string: raw), url.scheme == "https" else {
            throw SoundCloudError.invalidStream
        }
        await Self.streams.put(url, for: cacheKey)
        return url
    }
    private func clientID(forceRefresh: Bool = false) async throws -> String {
        if forceRefresh { UserDefaults.standard.removeObject(forKey: Self.clientIDKey) }
        if !forceRefresh, let saved = UserDefaults.standard.string(forKey: Self.clientIDKey), !saved.isEmpty { return saved }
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
                region.apply(to: &request)
                let (data, response) = try await URLSession.shared.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200,
                      let html = String(data: data, encoding: .utf8) else { continue }
                for pattern in patterns {
                    if let range = html.range(of: pattern, options: .regularExpression) {
                        let match = String(html[range])
                        if let capture = match.range(of: #"([A-Za-z0-9_-]{20,})"#, options: .regularExpression) {
                            let value = String(match[capture])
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
        region.apply(to: &request)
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
                guard let target = components.url else { throw SoundCloudError.invalidURL }
                return try await getJSON(target, retryingAuth: false)
            }
            throw SoundCloudError.http((response as? HTTPURLResponse)?.statusCode ?? -1)
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SoundCloudError.invalidResponse
        }
        return json
    }
    private enum SoundCloudError: Error {
        case clientIDUnavailable, invalidURL, invalidStream, invalidResponse, http(Int)
    }
}

