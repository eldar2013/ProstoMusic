import Foundation

protocol MusicCatalogProviding {
    func featuredTracks() async throws -> [Track]
    func randomTrack(from tracks: [Track]) -> Track?
}

/// Локальный каталог для разработки интерфейса.
/// Позже его можно заменить сетевым провайдером без изменений экранов.
struct DemoMusicCatalog: MusicCatalogProviding {
    func featuredTracks() async throws -> [Track] {
        Track.preview
    }

    func randomTrack(from tracks: [Track]) -> Track? {
        tracks.randomElement()
    }
}
