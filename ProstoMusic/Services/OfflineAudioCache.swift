import Foundation

// Shared downloader for progressive audio files from supported public catalogs.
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
            var request = URLRequest(url: url)
            request.timeoutInterval = 90
            request.setValue("audio/*,application/octet-stream,*/*;q=0.8", forHTTPHeaderField: "Accept")
            request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 Version/17.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
            session.downloadTask(with: request).resume()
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
        guard let response = downloadTask.response as? HTTPURLResponse,
              (200...299).contains(response.statusCode) else {
            finish(.failure(URLError(.badServerResponse))); return
        }
        let type = (response.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        let prefix = (try? FileHandle(forReadingFrom: location).read(upToCount: 512)) ?? Data()
        let textPrefix = String(data: prefix, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""
        let isPlaylist = type.contains("mpegurl") || textPrefix.hasPrefix("#extm3u")
        let isHTML = type.contains("text/html")
            || textPrefix.hasPrefix("<!doctype html")
            || textPrefix.hasPrefix("<html")
        let fileAttributes = try? FileManager.default.attributesOfItem(atPath: location.path)
        let fileSize = (fileAttributes?[.size] as? NSNumber)?.intValue ?? 0
        // Do not reject valid audio just because a CDN uses a non-standard MIME type
        // or an uncommon codec/container signature.
        guard !isPlaylist, !isHTML, fileSize > 0 else {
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
        guard let error else { return }
        let nsError = error as NSError
        let response = task.response as? HTTPURLResponse
        let status = response.map { String($0.statusCode) } ?? "нет HTTP-ответа"
        let contentType = response?.value(forHTTPHeaderField: "Content-Type") ?? "не указан"
        let host = response?.url?.host ?? task.originalRequest?.url?.host ?? "неизвестен"
        let diagnostic = "Загрузка прервана: \(nsError.domain) (\(nsError.code)); HTTP: \(status); тип: \(contentType); сервер: \(host)."
        finish(.failure(AudioDownloadError(message: diagnostic, underlying: error)))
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

private struct AudioDownloadError: LocalizedError {
    let message: String
    let underlying: Error
    var errorDescription: String? { message }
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
        let destination = cacheDirectory.appendingPathComponent(safeName(track.id) + ".audio")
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
