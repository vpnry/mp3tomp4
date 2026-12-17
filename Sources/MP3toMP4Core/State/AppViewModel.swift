import AppKit
import Foundation
import Observation
import UniformTypeIdentifiers

@MainActor
@Observable
public final class AppViewModel {
    public static let shared = AppViewModel()

    public static let supportedAudioExtensions: Set<String> = [
        "mp3", "m4a", "wav", "aiff", "aif", "flac", "aac", "ogg"
    ]
    public static let supportedImageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "heic", "heif", "webp", "tiff", "tif", "bmp"
    ]

    public var tracks: [TrackItem] = []
    public var selectedTrackID: UUID?
    public var settings: ExportSettings {
        didSet {
            settings.save(to: userDefaults)
            schedulePreviewUpdate()
        }
    }

    public var sharedCoverURL: URL? {
        didSet {
            settings.sharedCoverPath = sharedCoverURL?.path
            loadSharedCoverThumbnail()
            schedulePreviewUpdate()
        }
    }

    public private(set) var sharedCoverThumbnail: NSImage?
    public private(set) var previewImage: NSImage?
    public private(set) var isExporting: Bool = false
    public var bannerMessage: String?

    private let metadataLoader = AudioMetadataLoader()
    private let frameComposer = FrameComposer()
    private let videoExporter: VideoExporter
    private let userDefaults: UserDefaults

    private var previewTask: Task<Void, Never>?
    private var activeExportTask: Task<Void, Never>?

    public init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        self.videoExporter = VideoExporter(frameComposer: frameComposer)
        let loaded = ExportSettings.load(from: userDefaults)
        self.settings = loaded

        if let savedCoverPath = loaded.sharedCoverPath {
            let url = URL(fileURLWithPath: savedCoverPath)
            if FileManager.default.fileExists(atPath: url.path) {
                self.sharedCoverURL = url
            }
        }
        loadSharedCoverThumbnail()
    }

    public var selectedTrack: TrackItem? {
        guard let selectedTrackID else { return tracks.first }
        return tracks.first(where: { $0.id == selectedTrackID }) ?? tracks.first
    }

    public var selectedTrackIndex: Int? {
        guard let targetID = selectedTrack?.id else { return nil }
        return tracks.firstIndex(where: { $0.id == targetID })
    }

    public var customOutputFolderURL: URL? {
        get {
            guard let path = settings.customOutputFolderPath else { return nil }
            return URL(fileURLWithPath: path)
        }
        set {
            settings.customOutputFolderPath = newValue?.path
        }
    }

    public var customColorSwiftUI: RGBAColor {
        get { settings.customColor }
        set { settings.customColor = newValue }
    }

    public var pendingExportCount: Int {
        tracks.filter { !$0.status.isCompleted }.count
    }

    public var completedTracks: [TrackItem] {
        tracks.filter { $0.status.isCompleted }
    }

    public var totalQueueDurationText: String {
        let total = tracks.reduce(0.0) { $0 + $1.duration }
        let totalSeconds = Int(total.rounded())
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    public var canStartExport: Bool {
        guard !isExporting, !tracks.isEmpty else { return false }
        return tracks.contains { track in
            !track.status.isCompleted &&
            track.effectiveCoverSource(
                sharedCoverURL: sharedCoverURL,
                useEmbeddedArtwork: settings.useEmbeddedArtwork
            ).imageSource != nil
        }
    }

    public var exportDisabledReason: String? {
        if tracks.isEmpty {
            return "Add at least one MP3 or audio file."
        }
        let unexported = tracks.filter { !$0.status.isCompleted }
        if unexported.isEmpty {
            return "All queued tracks are exported."
        }
        let hasCoverForAny = unexported.contains {
            $0.effectiveCoverSource(
                sharedCoverURL: sharedCoverURL,
                useEmbeddedArtwork: settings.useEmbeddedArtwork
            ).imageSource != nil
        }
        if !hasCoverForAny {
            return "Add a cover image (or drop one on a track)."
        }
        return nil
    }

    public var latestCompletedOutputURL: URL? {
        if let selected = selectedTrack, let url = selected.status.outputURL {
            return url
        }
        return tracks.last(where: { $0.status.isCompleted })?.status.outputURL
    }

    // MARK: - File Intake

    public func handleDroppedURLs(_ urls: [URL]) {
        var audioURLs: [URL] = []
        var imageURLs: [URL] = []

        for url in urls {
            let ext = url.pathExtension.lowercased()
            if Self.supportedAudioExtensions.contains(ext) {
                audioURLs.append(url)
            } else if Self.supportedImageExtensions.contains(ext) {
                imageURLs.append(url)
            }
        }

        if let firstImage = imageURLs.first {
            setSharedCover(firstImage)
        }
        if !audioURLs.isEmpty {
            addAudioFiles(audioURLs)
        }
    }

    public func addAudioFiles(_ urls: [URL]) {
        let existingPaths = Set(tracks.map { $0.audioURL.standardizedFileURL.path })
        var addedIDs: [UUID] = []

        for url in urls {
            let ext = url.pathExtension.lowercased()
            guard Self.supportedAudioExtensions.contains(ext) else { continue }
            let standardized = url.standardizedFileURL
            guard !existingPaths.contains(standardized.path) else { continue }

            let fallbackTitle = standardized.deletingPathExtension().lastPathComponent
            let item = TrackItem(audioURL: standardized, title: fallbackTitle)
            tracks.append(item)
            addedIDs.append(item.id)

            Task {
                await loadMetadata(for: item.id, url: standardized)
            }
        }

        if selectedTrackID == nil, let first = addedIDs.first {
            selectedTrackID = first
        } else if let first = addedIDs.first, tracks.count == addedIDs.count {
            selectedTrackID = first
        }
        schedulePreviewUpdate()
    }

    private func loadMetadata(for trackID: UUID, url: URL) async {
        do {
            let meta = try await metadataLoader.load(from: url)
            guard let idx = tracks.firstIndex(where: { $0.id == trackID }) else { return }
            tracks[idx].title = meta.title
            tracks[idx].artist = meta.artist
            tracks[idx].album = meta.album
            tracks[idx].duration = meta.duration
            tracks[idx].embeddedArtworkData = meta.artworkData
            if selectedTrack?.id == trackID {
                schedulePreviewUpdate()
            }
        } catch {
            guard let idx = tracks.firstIndex(where: { $0.id == trackID }) else { return }
            tracks[idx].status = .failed(message: error.localizedDescription)
        }
    }

    public func setSharedCover(_ url: URL?) {
        guard let url else {
            sharedCoverURL = nil
            return
        }
        let ext = url.pathExtension.lowercased()
        guard Self.supportedImageExtensions.contains(ext) else { return }
        sharedCoverURL = url.standardizedFileURL
    }

    public func setCustomCover(_ url: URL?, for trackID: UUID) {
        guard let idx = tracks.firstIndex(where: { $0.id == trackID }) else { return }
        if let url {
            let ext = url.pathExtension.lowercased()
            guard Self.supportedImageExtensions.contains(ext) else { return }
            tracks[idx].customCoverURL = url.standardizedFileURL
        } else {
            tracks[idx].customCoverURL = nil
        }
        if tracks[idx].status.isCompleted {
            tracks[idx].status = .ready
        }
        if selectedTrack?.id == trackID {
            schedulePreviewUpdate()
        }
    }

    public func updateTitle(_ title: String, for trackID: UUID) {
        guard let idx = tracks.firstIndex(where: { $0.id == trackID }) else { return }
        tracks[idx].title = title
        if selectedTrack?.id == trackID {
            schedulePreviewUpdate()
        }
    }

    public func updateArtist(_ artist: String, for trackID: UUID) {
        guard let idx = tracks.firstIndex(where: { $0.id == trackID }) else { return }
        tracks[idx].artist = artist
        if selectedTrack?.id == trackID {
            schedulePreviewUpdate()
        }
    }

    public func selectTrack(_ trackID: UUID) {
        selectedTrackID = trackID
        schedulePreviewUpdate()
    }

    public func removeTrack(_ trackID: UUID) {
        tracks.removeAll { $0.id == trackID }
        if selectedTrackID == trackID {
            selectedTrackID = tracks.first?.id
        }
        schedulePreviewUpdate()
    }

    public func clearCompleted() {
        tracks.removeAll { $0.status.isCompleted }
        if let selectedTrackID, !tracks.contains(where: { $0.id == selectedTrackID }) {
            self.selectedTrackID = tracks.first?.id
        }
        schedulePreviewUpdate()
    }

    public func clearAll() {
        guard !isExporting else { return }
        tracks.removeAll()
        selectedTrackID = nil
        schedulePreviewUpdate()
    }

    public func resetTrackForReexport(_ trackID: UUID) {
        guard let idx = tracks.firstIndex(where: { $0.id == trackID }) else { return }
        tracks[idx].status = .ready
    }

    // MARK: - Open Panels & Finder

    public func openAudioPicker() {
        let panel = NSOpenPanel()
        panel.title = "Choose Audio Files"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [
            .mp3, .mpeg4Audio, .wav, .aiff, .audio
        ]
        if panel.runModal() == .OK {
            addAudioFiles(panel.urls)
        }
    }

    public func openSharedCoverPicker() {
        if let url = pickSingleImage(title: "Choose Cover Image") {
            setSharedCover(url)
        }
    }

    public func openTrackCoverPicker(for trackID: UUID) {
        if let url = pickSingleImage(title: "Choose Track Cover Image") {
            setCustomCover(url, for: trackID)
        }
    }

    public func openOutputFolderPicker() {
        let panel = NSOpenPanel()
        panel.title = "Choose Output Folder"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            settings.outputDestinationMode = .customFolder
            settings.customOutputFolderPath = url.path
        }
    }

    public func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func pickSingleImage(title: String) -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.image]
        return panel.runModal() == .OK ? panel.url : nil
    }

    // MARK: - Live Preview

    private func loadSharedCoverThumbnail() {
        guard let url = sharedCoverURL else {
            sharedCoverThumbnail = nil
            return
        }
        sharedCoverThumbnail = NSImage(contentsOf: url)
    }

    public func effectiveCoverForPreview() -> EffectiveCover {
        if let track = selectedTrack {
            return track.effectiveCoverSource(
                sharedCoverURL: sharedCoverURL,
                useEmbeddedArtwork: settings.useEmbeddedArtwork
            )
        }
        if let sharedCoverURL {
            return .shared(sharedCoverURL)
        }
        return .none
    }

    public func schedulePreviewUpdate() {
        previewTask?.cancel()

        guard let source = effectiveCoverForPreview().imageSource else {
            previewImage = nil
            return
        }

        let targetSize = previewPixelSize(for: settings.resolution)
        let trackTitle = selectedTrack?.title ?? "Song Title"
        let trackArtist = selectedTrack?.artist ?? "Artist Name"
        let currentSettings = settings
        let composer = frameComposer

        previewTask = Task {
            try? await Task.sleep(for: .milliseconds(35))
            if Task.isCancelled { return }

            let request = FrameCompositionRequest(
                imageSource: source,
                size: targetSize,
                framingMode: currentSettings.framingMode,
                blurIntensity: currentSettings.blurIntensity,
                fitColorMode: currentSettings.fitColorMode,
                customColor: currentSettings.customColor,
                showTextOverlay: currentSettings.showTextOverlay,
                overlayPosition: currentSettings.overlayPosition,
                title: trackTitle,
                artist: trackArtist
            )

            let rendered: NSImage? = await Task.detached(priority: .userInitiated) {
                guard let cgImage = try? composer.renderCGImage(request) else { return nil }
                return NSImage(cgImage: cgImage, size: targetSize)
            }.value

            if !Task.isCancelled {
                self.previewImage = rendered
            }
        }
    }

    private func previewPixelSize(for preset: ResolutionPreset) -> CGSize {
        let maxEdge: CGFloat = 960
        let w = CGFloat(preset.width)
        let h = CGFloat(preset.height)
        let scale = min(1.0, maxEdge / max(w, h))
        return CGSize(width: (w * scale).rounded(), height: (h * scale).rounded())
    }

    // MARK: - Export

    public func startExport() {
        guard !isExporting else { return }

        let targetIDs = tracks
            .filter { !$0.status.isCompleted }
            .map(\.id)

        guard !targetIDs.isEmpty else { return }

        isExporting = true
        bannerMessage = nil

        let currentSettings = settings
        let currentSharedCover = sharedCoverURL
        let currentCustomFolder = customOutputFolderURL
        let exporter = videoExporter

        activeExportTask = Task { [weak self] in
            guard let self else { return }
            var exportedCount = 0

            for trackID in targetIDs {
                if Task.isCancelled {
                    if let idx = tracks.firstIndex(where: { $0.id == trackID }), !tracks[idx].status.isCompleted {
                        tracks[idx].status = .cancelled
                    }
                    continue
                }

                guard let idx = tracks.firstIndex(where: { $0.id == trackID }) else { continue }
                let track = tracks[idx]

                guard let coverSource = track.effectiveCoverSource(
                    sharedCoverURL: currentSharedCover,
                    useEmbeddedArtwork: currentSettings.useEmbeddedArtwork
                ).imageSource else {
                    tracks[idx].status = .failed(message: "No cover image set for this track.")
                    continue
                }

                tracks[idx].status = .exporting(progress: 0.0)

                let outputURL = VideoExporter.uniqueOutputURL(
                    for: track.audioURL,
                    destinationMode: currentSettings.outputDestinationMode,
                    customFolderURL: currentCustomFolder
                )

                let frameRequest = FrameCompositionRequest(
                    imageSource: coverSource,
                    size: currentSettings.resolution.size,
                    framingMode: currentSettings.framingMode,
                    blurIntensity: currentSettings.blurIntensity,
                    fitColorMode: currentSettings.fitColorMode,
                    customColor: currentSettings.customColor,
                    showTextOverlay: currentSettings.showTextOverlay,
                    overlayPosition: currentSettings.overlayPosition,
                    title: track.title,
                    artist: track.artist
                )

                do {
                    let result = try await exporter.export(
                        audioURL: track.audioURL,
                        frameRequest: frameRequest,
                        targetBitrate: currentSettings.resolution.targetBitrate,
                        outputURL: outputURL
                    ) { [weak self] progress in
                        Task { @MainActor in
                            guard let self,
                                  let currentIdx = self.tracks.firstIndex(where: { $0.id == trackID }),
                                  self.tracks[currentIdx].status.isExporting else { return }
                            self.tracks[currentIdx].status = .exporting(progress: progress)
                        }
                    }

                    if let finalIdx = tracks.firstIndex(where: { $0.id == trackID }) {
                        tracks[finalIdx].status = .completed(
                            outputURL: result.outputURL,
                            elapsedSeconds: result.elapsedSeconds,
                            fileSizeBytes: result.fileSizeBytes
                        )
                    }
                    exportedCount += 1
                } catch VideoExporterError.cancelled {
                    if let finalIdx = tracks.firstIndex(where: { $0.id == trackID }) {
                        tracks[finalIdx].status = .cancelled
                    }
                } catch {
                    if let finalIdx = tracks.firstIndex(where: { $0.id == trackID }) {
                        tracks[finalIdx].status = .failed(message: error.localizedDescription)
                    }
                }
            }

            self.isExporting = false
            self.activeExportTask = nil
            if exportedCount > 0 {
                self.bannerMessage = exportedCount == 1
                    ? "Exported 1 MP4 video."
                    : "Exported \(exportedCount) MP4 videos."
            }
        }
    }

    public func cancelExport() {
        activeExportTask?.cancel()
    }
}
