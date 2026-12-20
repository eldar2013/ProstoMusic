import AVFoundation
import Combine
import Foundation
import MediaToolbox
import MediaPlayer
import UIKit

private final class AudioTapCookie {
    weak var owner: AudioPlayerService?
    private let updateLock = NSLock()
    private var lastSpectrumUpdate: CFTimeInterval = 0

    init(owner: AudioPlayerService) { self.owner = owner }

    func shouldPublishSpectrum() -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        updateLock.lock()
        defer { updateLock.unlock() }
        guard now - lastSpectrumUpdate >= 0.18 else { return false }
        lastSpectrumUpdate = now
        return true
    }
}

@MainActor
final class AudioMeter: ObservableObject {
    @Published fileprivate(set) var audioLevel: Double = 0
    @Published fileprivate(set) var audioSpectrum: [Double] = Array(repeating: 0, count: 8)
}

@MainActor
final class AudioPlayerService: ObservableObject {
    let meter = AudioMeter()
    @Published private(set) var currentTrack: Track?
    @Published private(set) var isPlaying = false
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var errorMessage: String?
    @Published private(set) var isDownloading = false
    @Published private(set) var isBuffering = false

    private let player = AVPlayer()
    private var audioTap: MTAudioProcessingTap?
    private var audioMix: AVAudioMix?
    private var queue: [Track] = []
    private var currentIndex = 0
    private var shufflesQueue = false
    private var shuffleHistory: [Track] = []
    private var shuffleHistoryIndex = -1
    private var timeObserver: Any?
    private var itemObserver: NSKeyValueObservation?
    private var timeControlObserver: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var streamURLRefresher: ((Track) async -> Track?)?
    private var retriedTrackIDs = Set<String>()
    private var lastNowPlayingSecond = -1
    private let artworkCache = NSCache<NSURL, UIImage>()
    private var activeArtworkURL: URL?
    private var artworkTask: Task<Void, Never>?

    func setStreamURLRefresher(_ refresher: @escaping (Track) async -> Track?) {
        streamURLRefresher = refresher
    }

    init() {
        player.automaticallyWaitsToMinimizeStalling = true
        configureRemoteCommands()
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                self.currentTime = max(time.seconds.isFinite ? time.seconds : 0, 0)
                if let seconds = self.player.currentItem?.duration.seconds, seconds.isFinite, seconds > 0 {
                    self.duration = seconds
                }
                self.isPlaying = self.player.timeControlStatus == .playing
                self.isBuffering = self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate
                let second = Int(self.currentTime)
                if second != self.lastNowPlayingSecond {
                    self.lastNowPlayingSecond = second
                    self.updateNowPlayingInfo()
                }
            }
        }
        timeControlObserver = player.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] player, _ in
            let waiting = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
            Task { @MainActor in self?.isBuffering = waiting }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] notification in
            Task { @MainActor in
                guard let self, notification.object as? AVPlayerItem === self.player.currentItem else { return }
                self.playNext()
            }
        }
    }

    deinit {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    }

    func select(_ track: Track, from tracks: [Track], shuffle: Bool = false) {
        shufflesQueue = shuffle
        shuffleHistory = shuffle ? [track] : []
        shuffleHistoryIndex = shuffle ? 0 : -1
        retriedTrackIDs.remove(track.id)
        if let index = tracks.firstIndex(where: { $0.id == track.id }) {
            queue = tracks
            currentIndex = index
        } else {
            queue = [track]
            currentIndex = 0
        }
        guard currentTrack?.id != track.id || currentTrack?.streamURL != track.streamURL else { return }
        currentTrack = track
        updateNowPlayingInfo()
        errorMessage = nil
        isPlaying = false
        isBuffering = false
        currentTime = 0
        duration = track.duration
        itemObserver = nil
        player.pause()
        player.replaceCurrentItem(with: AVPlayerItem(url: track.streamURL))
        observeCurrentItem()
    }

    func togglePlayback(_ track: Track, from tracks: [Track], shuffle: Bool = false) {
        if currentTrack?.id != track.id {
            select(track, from: tracks, shuffle: shuffle)
        }
        if isPlaying || player.timeControlStatus == .playing {
            pause()
        } else {
            play()
        }
    }

    /// Starts playback directly from the catalog stream URL. No full-file download is performed.
    func play() {
        guard currentTrack != nil else { return }
        if player.currentItem == nil, let track = currentTrack {
            player.replaceCurrentItem(with: AVPlayerItem(url: track.streamURL))
            observeCurrentItem()
        }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            player.play()
            isPlaying = true
            updateNowPlayingInfo()
            isBuffering = true
            errorMessage = nil
        } catch {
            errorMessage = "Не удалось запустить звук: \(error.localizedDescription)"
            isPlaying = false
        }
    }

    func pause() {
        player.pause()
        isPlaying = false
        isBuffering = false
        updateNowPlayingInfo()
    }

    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        currentTrack = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        artworkTask?.cancel()
        artworkTask = nil
        activeArtworkURL = nil
        lastNowPlayingSecond = -1
        currentTime = 0
        duration = 0
        meter.audioLevel = 0
        meter.meter.audioSpectrum = Array(repeating: 0, count: 8)
        isPlaying = false
        isBuffering = false
        errorMessage = nil
        itemObserver = nil
        audioTap = nil
        audioMix = nil
        queue = []
        currentIndex = 0
        shufflesQueue = false
        shuffleHistory = []
        shuffleHistoryIndex = -1
    }

    func seek(to fraction: Double) {
        guard duration > 0 else { return }
        let seconds = min(max(fraction, 0), 1) * duration
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        currentTime = seconds
    }

    func playNext() {
        guard !queue.isEmpty else { return }
        if shufflesQueue, queue.count > 1 {
            if shuffleHistoryIndex + 1 < shuffleHistory.count {
                shuffleHistoryIndex += 1
                loadQueueTrack(shuffleHistory[shuffleHistoryIndex])
                return
            }
            let candidates = queue.filter { $0.id != currentTrack?.id }
            guard let next = candidates.randomElement() else { return }
            shuffleHistory = Array(shuffleHistory.prefix(shuffleHistoryIndex + 1))
            shuffleHistory.append(next)
            shuffleHistoryIndex = shuffleHistory.count - 1
            loadQueueTrack(next)
            return
        }
        currentIndex = (currentIndex + 1) % queue.count
        loadQueueTrack(queue[currentIndex])
    }

    func restartCurrentTrack() {
        guard currentTrack != nil, player.currentItem != nil else { return }
        player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
            guard finished else { return }
            Task { @MainActor in
                self?.currentTime = 0
                self?.play()
            }
        }
    }

    func playPrevious() {
        if shufflesQueue {
            guard shuffleHistoryIndex > 0 else {
                seek(to: 0)
                return
            }
            shuffleHistoryIndex -= 1
            loadQueueTrack(shuffleHistory[shuffleHistoryIndex])
            return
        }
        if currentTime > 3 {
            seek(to: 0)
            return
        }
        guard !queue.isEmpty else { return }
        currentIndex = (currentIndex - 1 + queue.count) % queue.count
        loadQueueTrack(queue[currentIndex])
    }

    private func loadQueueTrack(_ track: Track) {
        currentTrack = track
        updateNowPlayingInfo()
        currentTime = 0
        duration = track.duration
        isBuffering = true
        errorMessage = nil
        player.pause()
        meter.audioLevel = 0
        meter.audioSpectrum = Array(repeating: 0, count: 8)
        audioTap = nil
        audioMix = nil
        player.replaceCurrentItem(with: AVPlayerItem(url: track.streamURL))
        observeCurrentItem()
        play()
    }

    private func observeCurrentItem() {
        guard let item = player.currentItem else { return }
        itemObserver = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            if item.status == .failed {
                Task { @MainActor in
                    guard let self, self.player.currentItem === item else { return }
                    await self.refreshFailedStream(for: item)
                }
            } else if item.status == .readyToPlay {
                Task { @MainActor in
                    guard let self, self.player.currentItem === item else { return }
                    self.isBuffering = self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate
                    self.installAudioMeter(on: item)
                }
            }
        }
    }

    private func refreshFailedStream(for item: AVPlayerItem) async {
        guard player.currentItem === item, let track = currentTrack else { return }
        guard track.id.hasPrefix("soundcloud:"), !retriedTrackIDs.contains(track.id),
              let streamURLRefresher else {
            errorMessage = "Источник не разрешил воспроизведение. Попробуй открыть эту песню позже."
            isPlaying = false
            isBuffering = false
            meter.audioLevel = 0
            return
        }

        retriedTrackIDs.insert(track.id)
        isBuffering = true
        errorMessage = nil
        guard let refreshed = await streamURLRefresher(track),
              player.currentItem === item,
              currentTrack?.id == track.id else {
            errorMessage = "Не удалось обновить ссылку на аудио. Возможно, источник временно недоступен."
            isPlaying = false
            isBuffering = false
            meter.audioLevel = 0
            return
        }

        currentTrack = refreshed
        if let index = queue.firstIndex(where: { $0.id == track.id }) {
            queue[index] = refreshed
        }
        player.pause()
        audioTap = nil
        audioMix = nil
        player.replaceCurrentItem(with: AVPlayerItem(url: refreshed.streamURL))
        observeCurrentItem()
        play()
    }

    private func installAudioMeter(on item: AVPlayerItem) {
        Task {
            do {
                let audioTracks = try await item.asset.loadTracks(withMediaType: .audio)
                guard let track = audioTracks.first,
                      player.currentItem === item,
                      audioTap == nil else { return }
                let cookie = AudioTapCookie(owner: self)
                var callbacks = MTAudioProcessingTapCallbacks(
                    version: kMTAudioProcessingTapCallbacksVersion_0,
                    clientInfo: UnsafeMutableRawPointer(Unmanaged.passRetained(cookie).toOpaque()),
                    init: { _, clientInfo, storageOut in storageOut.pointee = clientInfo },
                    finalize: { tap in
                        Unmanaged<AudioTapCookie>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
                    },
                    prepare: nil,
                    unprepare: nil,
                    process: { tap, requestedFrames, _, bufferList, framesOut, flagsOut in
                        let status = MTAudioProcessingTapGetSourceAudio(tap, requestedFrames, bufferList, flagsOut, nil, framesOut)
                        guard status == noErr else { return }
                        let cookie = Unmanaged<AudioTapCookie>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                        guard let owner = cookie.owner else { return }
                        // Publish metering at a bounded UI rate. Publishing @Published values
                        // for every audio render callback forces the whole player view to redraw.
                        guard cookie.shouldPublishSpectrum() else { return }
                        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
                        var sumSquares = 0.0
                        var sampleCount = 0
                        var spectrumSamples: [Float] = []
                        for buffer in buffers {
                            guard let data = buffer.mData,
                                  buffer.mDataByteSize >= UInt32(MemoryLayout<Float>.size) else { continue }
                            let count = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
                            let samples = data.bindMemory(to: Float.self, capacity: count)
                            for index in 0..<count {
                                let value = samples[index]
                                let sample = Double(value)
                                sumSquares += sample * sample
                                if index.isMultiple(of: 8), spectrumSamples.count < 512 {
                                    spectrumSamples.append(value)
                                }
                            }
                            sampleCount += count
                        }
                        guard sampleCount > 0 else { return }
                        let rms = min(sqrt(sumSquares / Double(sampleCount)) * 3.2, 1)
                        Task { @MainActor in
                            owner.updateAudioLevel(rms)
                            owner.updateAudioSpectrum(spectrumSamples)
                        }
                    }
                )
                var unmanagedTap: Unmanaged<MTAudioProcessingTap>?
                let status = MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &unmanagedTap)
                guard status == noErr, let tap = unmanagedTap?.takeRetainedValue() else { return }
                let parameters = AVMutableAudioMixInputParameters(track: track)
                parameters.audioTapProcessor = tap
                let mix = AVMutableAudioMix()
                mix.inputParameters = [parameters]
                audioTap = tap
                audioMix = mix
                item.audioMix = mix
            } catch {
                // Metering is optional; playback remains available if a source hides its audio track.
            }
        }
    }


    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true
        center.changePlaybackPositionCommand.isEnabled = true

        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.play() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.isPlaying { self.pause() } else { self.play() }
            }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playNext() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playPrevious() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in
                guard let self, self.duration > 0 else { return }
                self.player.seek(to: CMTime(seconds: event.positionTime, preferredTimescale: 600))
                self.currentTime = event.positionTime
                self.updateNowPlayingInfo()
            }
            return .success
        }
    }

    private func updateNowPlayingInfo() {
        guard let track = currentTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }

        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        info[MPMediaItemPropertyTitle] = track.title
        info[MPMediaItemPropertyArtist] = track.artist
        info[MPMediaItemPropertyAlbumTitle] = track.album
        info[MPMediaItemPropertyPlaybackDuration] = duration > 0 ? duration : track.duration
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTime
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
        info[MPNowPlayingInfoPropertyMediaType] = MPNowPlayingInfoMediaType.audio.rawValue

        if activeArtworkURL != track.artworkURL {
            artworkTask?.cancel()
            artworkTask = nil
            activeArtworkURL = track.artworkURL
            info.removeValue(forKey: MPMediaItemPropertyArtwork)

            if let artworkURL = track.artworkURL {
                if let cachedImage = artworkCache.object(forKey: artworkURL as NSURL) {
                    info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: cachedImage.size) { _ in cachedImage }
                } else {
                    artworkTask = loadNowPlayingArtwork(from: artworkURL, forTrackID: track.id)
                }
            }
        }

        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func loadNowPlayingArtwork(from url: URL, forTrackID trackID: String) -> Task<Void, Never> {
        Task { [weak self] in
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                guard let image = UIImage(data: data),
                      let self,
                      self.currentTrack?.id == trackID,
                      self.currentTrack?.artworkURL == url,
                      self.activeArtworkURL == url else { return }

                self.artworkCache.setObject(image, forKey: url as NSURL)
                var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
                info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
                MPNowPlayingInfoCenter.default().nowPlayingInfo = info
                self.artworkTask = nil
            } catch {
                guard let self, self.currentTrack?.id == trackID, self.activeArtworkURL == url else { return }
                self.artworkTask = nil
            }
        }
    }

    fileprivate func updateAudioLevel(_ level: Double) {
        meter.audioLevel = meter.audioLevel * 0.58 + level * 0.42
    }

    fileprivate func updateAudioSpectrum(_ samples: [Float]) {
        guard samples.count > 16 else { return }
        // The tap keeps every fourth source sample. This is close to 11-12 kHz
        // for the common 44.1/48 kHz playback formats.
        let frequencies = [55.0, 90.0, 160.0, 320.0, 650.0, 1_300.0, 2_600.0, 4_800.0]
        let sampleRate = 12_000.0
        let count = Double(samples.count)
        let measured = frequencies.enumerated().map { index, frequency -> Double in
            let omega = 2.0 * Double.pi * frequency / sampleRate
            let coefficient = 2.0 * cos(omega)
            var previous = 0.0
            var previousPrevious = 0.0
            for sample in samples {
                let current = Double(sample) + coefficient * previous - previousPrevious
                previousPrevious = previous
                previous = current
            }
            let power = max(previous * previous + previousPrevious * previousPrevious
                - coefficient * previous * previousPrevious, 0)
            // Compress the huge dynamic range so quiet bass notes still move the display.
            let rawAmplitude = min(sqrt(power) * 2.0 / count, 1.0)
            let sensitivity = index < 3 ? 9.0 : 6.2
            return min(pow(rawAmplitude, 0.58) * sensitivity, 1.0)
        }
        meter.audioSpectrum = zip(meter.audioSpectrum, measured).map { old, new in
            old * 0.42 + new * 0.58
        }
    }
}
