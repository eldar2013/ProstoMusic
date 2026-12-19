import Foundation
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let pmpls = UTType(exportedAs: "com.prostomusic.playlist", conformingTo: .json)
}

/// Portable ProstoMusic favorites playlist. Versioned so future app versions can
/// evolve the format without silently accepting incompatible files.
struct PMPlaylistDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.pmpls] }

    let tracks: [Track]

    init(tracks: [Track]) {
        self.tracks = tracks
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw PMPlaylistError.emptyFile
        }
        self.tracks = try Self.decode(from: data)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let payload = PMPlaylistPayload(
            format: "ProstoMusicPlaylist",
            version: 1,
            exportedAt: Date(),
            tracks: tracks
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return FileWrapper(regularFileWithContents: try encoder.encode(payload))
    }

    static func decode(from data: Data) throws -> [Track] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let payload = try decoder.decode(PMPlaylistPayload.self, from: data)
        guard payload.format == "ProstoMusicPlaylist", payload.version == 1 else {
            throw PMPlaylistError.unsupportedFormat
        }
        guard payload.tracks.count <= 5000,
              payload.tracks.allSatisfy({ !$0.id.isEmpty && !$0.title.isEmpty }) else {
            throw PMPlaylistError.invalidTracks
        }
        return payload.tracks
    }
}

private struct PMPlaylistPayload: Codable {
    let format: String
    let version: Int
    let exportedAt: Date
    let tracks: [Track]
}

private enum PMPlaylistError: LocalizedError {
    case emptyFile
    case unsupportedFormat
    case invalidTracks

    var errorDescription: String? {
        switch self {
        case .emptyFile: return "Файл плейлиста пуст."
        case .unsupportedFormat: return "Это не поддерживаемый плейлист ProstoMusic."
        case .invalidTracks: return "Файл содержит некорректные данные песен."
        }
    }
}
