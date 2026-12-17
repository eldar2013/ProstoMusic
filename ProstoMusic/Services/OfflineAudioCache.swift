import Foundation

actor OfflineAudioCache {
    static let shared = OfflineAudioCache()
    private let folderName = "ProstoMusicAudio"

    private var cacheDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = base.appendingPathComponent(folderName, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    func cachedURL(for track: Track) -> URL? {
        let file = cacheDirectory.appendingPathComponent(safeName(track.id) + ".mp3")
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    func localOrDownload(_ track: Track) async throws -> URL {
        if let cached = cachedURL(for: track) { return cached }
        let (temporaryURL, response) = try await URLSession.shared.download(from: track.streamURL)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        guard !contentType.contains("mpegurl"), !contentType.contains("vnd.apple.mpegurl"),
              contentType.hasPrefix("audio/") || contentType.contains("octet-stream") else {
            try? FileManager.default.removeItem(at: temporaryURL)
            throw URLError(.cannotDecodeContentData)
        }
        let destination = cacheDirectory.appendingPathComponent(safeName(track.id) + ".mp3")
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: temporaryURL, to: destination)
        return destination
    }

    func remove(_ track: Track) {
        guard let file = cachedURL(for: track) else { return }
        try? FileManager.default.removeItem(at: file)
    }

    private func safeName(_ value: String) -> String {
        value.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? String($0) : "_" }.joined()
    }
}
