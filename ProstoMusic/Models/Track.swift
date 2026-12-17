import Foundation

struct Track: Identifiable, Hashable, Codable {
    let id: String
    let title: String
    let artist: String
    let album: String
    let duration: TimeInterval
    let symbol: String
    let tintName: String
    let streamURL: URL
    let artworkURL: URL?
    let licenseURL: String
    let sourceURL: URL

    init(
        id: String,
        title: String,
        artist: String,
        album: String = "",
        duration: TimeInterval,
        symbol: String = "music.note",
        tintName: String = "indigo",
        streamURL: URL,
        artworkURL: URL? = nil,
        licenseURL: String,
        sourceURL: URL
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.symbol = symbol
        self.tintName = tintName
        self.streamURL = streamURL
        self.artworkURL = artworkURL
        self.licenseURL = licenseURL
        self.sourceURL = sourceURL
    }
}


extension Track {
    func replacingStreamURL(with url: URL) -> Track {
        Track(id: id, title: title, artist: artist, album: album, duration: duration,
              symbol: symbol, tintName: tintName, streamURL: url, artworkURL: artworkURL,
              licenseURL: licenseURL, sourceURL: sourceURL)
    }
}
