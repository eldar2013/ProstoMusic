import Foundation

private final class AudioDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let progressHandler: @Sendable (Double) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<URL, Error>?
    private var session: URLSession?

    init(destination: URL, progress: @escaping @Sendable (Double) -> Void) {
        self.destination = destination
        self.progressHandler = progress
    }

    func download(from url: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            let session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
            self.session = session
            session.downloadTask(with: url).resume()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        progressHandler(min(max(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite), 0), 1))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        guard let response = downloadTask.response as? HTTPURLResponse, response.statusCode == 200 else {
            finish(.failure(URLError(.badServerResponse))); return
        }
        let type = (response.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        let isAudio = type.hasPrefix("audio/")
            || type.contains("octet-stream")
            || type.contains("application/ogg")
            || type.contains("application/mp4")
        let isPlaylist = type.contains("mpegurl") || type.contains("x-mpegurl")
        guard isAudio, !isPlaylist else {
            finish(.failure(URLError(.cannotDecodeContentData))); return
        }
        do {
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: location, to: destination)
            progressHandler(1)
            finish(.success(destination))
        } catch { finish(.failure(error)) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { finish(.failure(error)) }
    }

    private func finish(_ result: Result<URL, Error>) {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        let session = self.session
        self.session = nil
        lock.unlock()
        guard let continuation else { return }
        session?.finishTasksAndInvalidate()
        continuation.resume(with: result)
    }
}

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
        let file = cacheDirectory.appendingPathComponent(safeName(track.id) + ".audio")
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    func localOrDownload(_ track: Track,
                         progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> URL {
        if let cached = cachedURL(for: track) { progress(1); return cached }
        let destination = cacheDirectory.appendingPathComponent(safeName(track.id) + ".mp3")
        return try await AudioDownloadDelegate(destination: destination, progress: progress).download(from: track.streamURL)
    }

    func remove(_ track: Track) {
        guard let file = cachedURL(for: track) else { return }
        try? FileManager.default.removeItem(at: file)
    }

    private func safeName(_ value: String) -> String {
        value.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? String($0) : "_" }.joined()
    }
}
