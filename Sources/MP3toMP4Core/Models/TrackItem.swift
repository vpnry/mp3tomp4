import Foundation

public enum CoverImageSource: Sendable, Equatable {
    case url(URL)
    case data(Data)
}

public enum EffectiveCover: Sendable, Equatable {
    case custom(URL)
    case embedded(Data)
    case shared(URL)
    case none

    public var imageSource: CoverImageSource? {
        switch self {
        case .custom(let url): return .url(url)
        case .embedded(let data): return .data(data)
        case .shared(let url): return .url(url)
        case .none: return nil
        }
    }

    public var badgeLabel: String? {
        switch self {
        case .custom: return "Custom"
        case .embedded: return "Embedded"
        case .shared: return "Default"
        case .none: return nil
        }
    }
}

public enum TrackStatus: Sendable, Equatable {
    case ready
    case exporting(progress: Double)
    case completed(outputURL: URL, elapsedSeconds: Double, fileSizeBytes: Int64)
    case failed(message: String)
    case cancelled

    public var isCompleted: Bool {
        if case .completed = self { return true }
        return false
    }

    public var isExporting: Bool {
        if case .exporting = self { return true }
        return false
    }

    public var outputURL: URL? {
        if case .completed(let url, _, _) = self { return url }
        return nil
    }
}

public struct TrackItem: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let audioURL: URL
    public var title: String
    public var artist: String
    public var album: String
    public var duration: TimeInterval
    public var embeddedArtworkData: Data?
    public var customCoverURL: URL?
    public var status: TrackStatus

    public init(
        id: UUID = UUID(),
        audioURL: URL,
        title: String,
        artist: String = "",
        album: String = "",
        duration: TimeInterval = 0,
        embeddedArtworkData: Data? = nil,
        customCoverURL: URL? = nil,
        status: TrackStatus = .ready
    ) {
        self.id = id
        self.audioURL = audioURL
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.embeddedArtworkData = embeddedArtworkData
        self.customCoverURL = customCoverURL
        self.status = status
    }

    public var fileName: String {
        audioURL.lastPathComponent
    }

    public func effectiveCoverSource(sharedCoverURL: URL?, useEmbeddedArtwork: Bool) -> EffectiveCover {
        if let customCoverURL {
            return .custom(customCoverURL)
        }
        if useEmbeddedArtwork, let embeddedArtworkData, !embeddedArtworkData.isEmpty {
            return .embedded(embeddedArtworkData)
        }
        if let sharedCoverURL {
            return .shared(sharedCoverURL)
        }
        return .none
    }

    public var formattedDuration: String {
        guard duration.isFinite, duration > 0 else { return "0:00" }
        let totalSeconds = Int(duration.rounded())
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
}
