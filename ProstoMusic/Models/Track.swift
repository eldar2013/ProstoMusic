import Foundation

struct Track: Identifiable, Hashable {
    let id: UUID
    let title: String
    let artist: String
    let album: String
    let duration: TimeInterval
    let symbol: String
    let tintName: String

    init(
        id: UUID = UUID(),
        title: String,
        artist: String,
        album: String,
        duration: TimeInterval,
        symbol: String = "music.note",
        tintName: String = "indigo"
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.symbol = symbol
        self.tintName = tintName
    }

    static let preview: [Track] = [
        Track(title: "Midnight City", artist: "M83", album: "Hurry Up, We're Dreaming", duration: 243, symbol: "moon.stars.fill", tintName: "purple"),
        Track(title: "Intro", artist: "The xx", album: "xx", duration: 128, symbol: "sparkles", tintName: "teal"),
        Track(title: "Sunset Lover", artist: "Petit Biscuit", album: "Presence", duration: 214, symbol: "sunset.fill", tintName: "orange"),
        Track(title: "A Moment Apart", artist: "ODESZA", album: "A Moment Apart", duration: 235, symbol: "waveform", tintName: "blue"),
        Track(title: "Awake", artist: "Tycho", album: "Awake", duration: 296, symbol: "cloud.sun.fill", tintName: "cyan")
    ]
}
