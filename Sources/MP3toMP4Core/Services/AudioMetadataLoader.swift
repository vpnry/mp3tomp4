@preconcurrency import AVFoundation
import Foundation

public struct AudioMetadata: Sendable, Equatable {
    public let title: String
    public let artist: String
    public let album: String
    public let duration: TimeInterval
    public let artworkData: Data?

    public init(
        title: String,
        artist: String,
        album: String,
        duration: TimeInterval,
        artworkData: Data?
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.artworkData = artworkData
    }
}

public enum AudioMetadataError: LocalizedError, Sendable {
    case unreadableAudioFile(String)

    public var errorDescription: String? {
        switch self {
        case .unreadableAudioFile(let name):
            return "Could not read audio file \"\(name)\"."
        }
    }
}

public struct AudioMetadataLoader: Sendable {
    public init() {}

    public func load(from url: URL) async throws -> AudioMetadata {
        let asset = AVURLAsset(url: url)

        let durationTime = try await asset.load(.duration)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        guard !audioTracks.isEmpty else {
            throw AudioMetadataError.unreadableAudioFile(url.lastPathComponent)
        }

        let durationSeconds = durationTime.isValid && durationTime.seconds.isFinite
            ? max(0, durationTime.seconds)
            : 0

        let commonMetadata = try await asset.load(.commonMetadata)

        var title = ""
        var artist = ""
        var album = ""
        var artworkData: Data?

        for item in commonMetadata {
            guard let commonKey = item.commonKey else { continue }
            switch commonKey {
            case .commonKeyTitle:
                if title.isEmpty, let value = try? await item.load(.stringValue) {
                    title = value.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            case .commonKeyArtist:
                if artist.isEmpty, let value = try? await item.load(.stringValue) {
                    artist = value.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            case .commonKeyAlbumName:
                if album.isEmpty, let value = try? await item.load(.stringValue) {
                    album = value.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            case .commonKeyArtwork:
                if artworkData == nil, let value = try? await item.load(.dataValue), !value.isEmpty {
                    artworkData = value
                }
            default:
                break
            }
        }

        if title.isEmpty {
            title = url.deletingPathExtension().lastPathComponent
        }

        return AudioMetadata(
            title: title,
            artist: artist,
            album: album,
            duration: durationSeconds,
            artworkData: artworkData
        )
    }
}
