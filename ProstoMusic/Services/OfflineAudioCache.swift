import AVFoundation
import Foundation

// Downloads progressive audio files and native HLS offline packages.
private final class AudioDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let progressHandler: @Sendable (Double) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<URL, Error>?
    private var session: URLSession?
    private var downloadTask: URLSessionDownloadTask?

    init(destination: URL, progress: @escaping @Sendable (Double) -> Void) {
        self.destination = destination
        self.progressHandler = progress
    }

    func download(from url: URL) async throws -> URL {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                lock.lock()
                self.continuation = continuation
                let session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
                self.session = session
                var request = URLRequest(url: url)
                request.timeoutInterval = 90
                request.setValue("audio/*,application/octet-stream,*/*;q=0.8", forHTTPHeaderField: "Accept")
                request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 Version/17.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
                let task = session.downloadTask(with: request)
                self.downloadTask = task
                let cancelled = Task.isCancelled
                lock.unlock()
                if cancelled { self.cancel() } else { task.resume() }
            }
        } onCancel: {
            self.cancel()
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
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let isPlaylist = type.contains("mpegurl") || textPrefix.hasPrefix("#extm3u")
        let isHTML = type.contains("text/html") || textPrefix.hasPrefix("<!doctype html") || textPrefix.hasPrefix("<html")
        let fileAttributes = try? FileManager.default.attributesOfItem(atPath: location.path)
        let fileSize = (fileAttributes?[.size] as? NSNumber)?.intValue ?? 0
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
        finish(.failure(AudioDownloadError(
            message: "Загрузка прервана: \(nsError.domain) (\(nsError.code)); HTTP: \(status); тип: \(contentType); сервер: \(host).",
            underlying: error
        )))
    }

    func cancel() {
        lock.lock()
        let task = downloadTask
        lock.unlock()
        task?.cancel()
        finish(.failure(CancellationError()))
    }

    private func finish(_ result: Result<URL, Error>) {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        let session = self.session
        self.session = nil
        self.downloadTask = nil
        lock.unlock()
        guard let continuation else { return }
        session?.finishTasksAndInvalidate()
        continuation.resume(with: result)
    }
}

private final class HLSAssetDownloadDelegate: NSObject, AVAssetDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let progressHandler: @Sendable (Double) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<URL, Error>?
    private var session: AVAssetDownloadURLSession?
    private var assetTask: AVAssetDownloadTask?
    private var completed = false

    init(destination: URL, progress: @escaping @Sendable (Double) -> Void) {
        self.destination = destination
        self.progressHandler = progress
        super.init()
    }

    func download(from url: URL, title: String) async throws -> URL {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                lock.lock()
                self.continuation = continuation
                let configuration = URLSessionConfiguration.default
                configuration.timeoutIntervalForResource = 60 * 60 * 4
                let session = AVAssetDownloadURLSession(configuration: configuration, assetDownloadDelegate: self, delegateQueue: OperationQueue())
                self.session = session
                let asset = AVURLAsset(url: url)
                guard let task = session.makeAssetDownloadTask(asset: asset, assetTitle: title, assetArtworkData: nil, options: nil) else {
                    lock.unlock()
                    finish(.failure(URLError(.cannotCreateFile)))
                    return
                }
                self.assetTask = task
                let cancelled = Task.isCancelled
                lock.unlock()
                if cancelled { self.cancel() } else { task.resume() }
            }
        } onCancel: {
            self.cancel()
        }
    }

    func urlSession(_ session: URLSession, assetDownloadTask: AVAssetDownloadTask,
                    didLoad timeRange: CMTimeRange, totalTimeRangesLoaded loadedTimeRanges: [NSValue],
                    timeRangeExpectedToLoad: CMTimeRange) {
        let expected = timeRangeExpectedToLoad.duration.seconds
        guard expected.isFinite, expected > 0 else { return }
        let loaded = loadedTimeRanges.reduce(0.0) { total, value in
            let seconds = value.timeRangeValue.duration.seconds
            return total + (seconds.isFinite && seconds > 0 ? seconds : 0)
        }
        progressHandler(min(max(loaded / expected, 0), 0.99))
    }

    func urlSession(_ session: URLSession, assetDownloadTask: AVAssetDownloadTask,
                    didFinishDownloadingTo location: URL) {
        do {
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: location, to: destination)
            progressHandler(1)
            finish(.success(destination))
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        let nsError = error as NSError
        finish(.failure(AudioDownloadError(
            message: "Не удалось сохранить HLS-поток: \(nsError.localizedDescription) (\(nsError.domain), \(nsError.code)). Возможно, сервер запрещает офлайн-загрузку.",
            underlying: error
        )))
    }

    func cancel() {
        lock.lock()
        let task = assetTask
        lock.unlock()
        task?.cancel()
        finish(.failure(CancellationError()))
    }

    private func finish(_ result: Result<URL, Error>) {
        lock.lock()
        guard !completed else { lock.unlock(); return }
        completed = true
        let continuation = self.continuation
        self.continuation = nil
        let session = self.session
        self.session = nil
        self.assetTask = nil
        lock.unlock()
        session?.finishTasksAndInvalidate()
        continuation?.resume(with: result)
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
        let base = safeName(track.id)
        let progressive = cacheDirectory.appendingPathComponent(base + ".audio")
        if FileManager.default.fileExists(atPath: progressive.path) { return progressive }
        let hlsPackage = cacheDirectory.appendingPathComponent(base + ".movpkg", isDirectory: true)
        return FileManager.default.fileExists(atPath: hlsPackage.path) ? hlsPackage : nil
    }

    func localOrDownload(_ track: Track,
                         progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> URL {
        if let cached = cachedURL(for: track) { progress(1); return cached }
        let base = safeName(track.id)
        if track.streamURL.pathExtension.lowercased() == "m3u8" {
            let destination = cacheDirectory.appendingPathComponent(base + ".movpkg", isDirectory: true)
            return try await HLSAssetDownloadDelegate(destination: destination, progress: progress)
                .download(from: track.streamURL, title: track.title)
        }
        let destination = cacheDirectory.appendingPathComponent(base + ".audio")
        return try await AudioDownloadDelegate(destination: destination, progress: progress).download(from: track.streamURL)
    }

    func remove(_ track: Track) {
        let base = safeName(track.id)
        for suffix in [".audio", ".movpkg"] {
            let url = cacheDirectory.appendingPathComponent(base + suffix)
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func safeName(_ value: String) -> String {
        value.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? String($0) : "_" }.joined()
    }
}
