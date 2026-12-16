import AVFoundation
import Combine
import Foundation

@MainActor
final class AudioPlayerService: ObservableObject {
    @Published private(set) var currentTrack: Track?
    @Published private(set) var isPlaying = false
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var errorMessage: String?

    private let player = AVPlayer()
    private var queue: [Track] = []
    private var currentIndex = 0
    private var timeObserver: Any?
    private var itemObserver: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?

    init() {
        player.automaticallyWaitsToMinimizeStalling = true
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                self.currentTime = max(time.seconds.isFinite ? time.seconds : 0, 0)
                if let itemDuration = self.player.currentItem?.duration.seconds,
                   itemDuration.isFinite, itemDuration > 0 {
                    self.duration = itemDuration
                }
                self.isPlaying = self.player.timeControlStatus == .playing
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            Task { @MainActor in
                guard let self,
                      notification.object as? AVPlayerItem === self.player.currentItem else { return }
                self.playNext()
            }
        }
    }

    deinit {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    }

    func select(_ track: Track, from tracks: [Track]) {
        if let index = tracks.firstIndex(where: { $0.id == track.id }) {
            queue = tracks
            currentIndex = index
        } else {
            queue = [track]
            currentIndex = 0
        }

        guard currentTrack?.id != track.id else { return }
        currentTrack = track
        errorMessage = nil
        isPlaying = false
        currentTime = 0
        duration = track.duration
        itemObserver = nil
        player.pause()
        player.replaceCurrentItem(with: AVPlayerItem(url: track.streamURL))
        observeCurrentItem()
    }

    func togglePlayback(_ track: Track, from tracks: [Track]) {
        if currentTrack?.id != track.id {
            select(track, from: tracks)
        }

        if isPlaying || player.timeControlStatus == .playing {
            pause()
        } else {
            play()
        }
    }

    func play() {
        guard currentTrack != nil else { return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            player.play()
            isPlaying = true
            errorMessage = nil
        } catch {
            errorMessage = "Не удалось запустить звук: \(error.localizedDescription)"
            isPlaying = false
        }
    }

    func pause() {
        player.pause()
        isPlaying = false
    }

    func seek(to fraction: Double) {
        guard duration > 0 else { return }
        let seconds = min(max(fraction, 0), 1) * duration
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        currentTime = seconds
    }

    func playNext() {
        guard !queue.isEmpty else { return }
        currentIndex = (currentIndex + 1) % queue.count
        let track = queue[currentIndex]
        currentTrack = track
        currentTime = 0
        duration = track.duration
        player.replaceCurrentItem(with: AVPlayerItem(url: track.streamURL))
        observeCurrentItem()
        play()
    }

    func playPrevious() {
        if currentTime > 3 {
            seek(to: 0)
            return
        }
        guard !queue.isEmpty else { return }
        currentIndex = (currentIndex - 1 + queue.count) % queue.count
        let track = queue[currentIndex]
        currentTrack = track
        currentTime = 0
        duration = track.duration
        player.replaceCurrentItem(with: AVPlayerItem(url: track.streamURL))
        observeCurrentItem()
        play()
    }

    private func observeCurrentItem() {
        guard let item = player.currentItem else { return }
        itemObserver = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            Task { @MainActor in
                self?.errorMessage = item.error?.localizedDescription ?? "Не удалось загрузить аудио."
                self?.isPlaying = false
            }
        }
    }
}
