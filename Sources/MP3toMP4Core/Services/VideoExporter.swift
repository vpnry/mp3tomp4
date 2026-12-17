@preconcurrency import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
import os

public struct ExportResult: Sendable, Equatable {
    public let outputURL: URL
    public let elapsedSeconds: Double
    public let fileSizeBytes: Int64

    public init(outputURL: URL, elapsedSeconds: Double, fileSizeBytes: Int64) {
        self.outputURL = outputURL
        self.elapsedSeconds = elapsedSeconds
        self.fileSizeBytes = fileSizeBytes
    }
}

public enum VideoExporterError: LocalizedError, Sendable {
    case missingAudioTrack
    case invalidAudioDuration
    case readerFailed(String)
    case writerFailed(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .missingAudioTrack:
            return "No playable audio track was found in this file."
        case .invalidAudioDuration:
            return "Audio duration could not be determined."
        case .readerFailed(let message):
            return "Audio decoding failed: \(message)"
        case .writerFailed(let message):
            return "MP4 encoding failed: \(message)"
        case .cancelled:
            return "Export cancelled."
        }
    }
}

private final class SendableBox<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) {
        self.value = value
    }
}

private struct ExportCoordinatorState: Sendable {
    var videoFinished = false
    var audioFinished = false
    var cancelled = false
    var nextVideoFrameIndex = 0
    var videoProgress: Double = 0
    var audioProgress: Double = 0
}

private final class ActiveExportSession: @unchecked Sendable {
    let reader: AVAssetReader
    let readerOutput: AVAssetReaderTrackOutput
    let writer: AVAssetWriter
    let videoInput: AVAssetWriterInput
    let pixelBufferAdaptor: AVAssetWriterInputPixelBufferAdaptor
    let audioInput: AVAssetWriterInput
    let pixelBuffer: CVPixelBuffer
    let totalDurationSeconds: Double
    let totalVideoFrames: Int
    let stateLock = OSAllocatedUnfairLock(initialState: ExportCoordinatorState())

    init(
        reader: AVAssetReader,
        readerOutput: AVAssetReaderTrackOutput,
        writer: AVAssetWriter,
        videoInput: AVAssetWriterInput,
        pixelBufferAdaptor: AVAssetWriterInputPixelBufferAdaptor,
        audioInput: AVAssetWriterInput,
        pixelBuffer: CVPixelBuffer,
        totalDurationSeconds: Double,
        totalVideoFrames: Int
    ) {
        self.reader = reader
        self.readerOutput = readerOutput
        self.writer = writer
        self.videoInput = videoInput
        self.pixelBufferAdaptor = pixelBufferAdaptor
        self.audioInput = audioInput
        self.pixelBuffer = pixelBuffer
        self.totalDurationSeconds = totalDurationSeconds
        self.totalVideoFrames = totalVideoFrames
    }

    func cancel() {
        stateLock.withLock { $0.cancelled = true }
        reader.cancelReading()
        writer.cancelWriting()
    }

    func run(onProgress: @escaping @Sendable (Double) -> Void) async throws {
        let videoQueue = DispatchQueue(label: "com.mp3tomp4.export.video")
        let audioQueue = DispatchQueue(label: "com.mp3tomp4.export.audio")

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let group = DispatchGroup()

            group.enter()
            videoInput.requestMediaDataWhenReady(on: videoQueue) {
                while self.videoInput.isReadyForMoreMediaData {
                    let (isCancelled, frameIndex) = self.stateLock.withLock { state in
                        (state.cancelled, state.nextVideoFrameIndex)
                    }
                    if isCancelled || self.writer.status == .failed || self.writer.status == .cancelled {
                        let shouldLeave = self.stateLock.withLock { state -> Bool in
                            guard !state.videoFinished else { return false }
                            state.videoFinished = true
                            return true
                        }
                        if shouldLeave {
                            self.videoInput.markAsFinished()
                            group.leave()
                        }
                        return
                    }

                    if frameIndex < self.totalVideoFrames {
                        let pts = CMTime(value: Int64(frameIndex), timescale: 1)
                        if !self.pixelBufferAdaptor.append(self.pixelBuffer, withPresentationTime: pts) {
                            let shouldLeave = self.stateLock.withLock { state -> Bool in
                                guard !state.videoFinished else { return false }
                                state.videoFinished = true
                                return true
                            }
                            if shouldLeave {
                                self.videoInput.markAsFinished()
                                group.leave()
                            }
                            return
                        }

                        let combined = self.stateLock.withLock { state -> Double in
                            state.nextVideoFrameIndex = frameIndex + 1
                            state.videoProgress = Double(state.nextVideoFrameIndex) / Double(self.totalVideoFrames)
                            return min(0.98, state.videoProgress * 0.25 + state.audioProgress * 0.75)
                        }
                        onProgress(combined)
                    } else {
                        let shouldLeave = self.stateLock.withLock { state -> Bool in
                            guard !state.videoFinished else { return false }
                            state.videoFinished = true
                            state.videoProgress = 1.0
                            return true
                        }
                        if shouldLeave {
                            self.videoInput.markAsFinished()
                            group.leave()
                        }
                        return
                    }
                }
            }

            group.enter()
            audioInput.requestMediaDataWhenReady(on: audioQueue) {
                while self.audioInput.isReadyForMoreMediaData {
                    let isCancelled = self.stateLock.withLock { $0.cancelled }
                    if isCancelled || self.writer.status == .failed || self.writer.status == .cancelled {
                        let shouldLeave = self.stateLock.withLock { state -> Bool in
                            guard !state.audioFinished else { return false }
                            state.audioFinished = true
                            return true
                        }
                        if shouldLeave {
                            self.audioInput.markAsFinished()
                            group.leave()
                        }
                        return
                    }

                    if let sampleBuffer = self.readerOutput.copyNextSampleBuffer() {
                        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                        if !self.audioInput.append(sampleBuffer) {
                            let shouldLeave = self.stateLock.withLock { state -> Bool in
                                guard !state.audioFinished else { return false }
                                state.audioFinished = true
                                return true
                            }
                            if shouldLeave {
                                self.audioInput.markAsFinished()
                                group.leave()
                            }
                            return
                        }
                        let ap = min(1.0, max(0.0, pts.seconds / self.totalDurationSeconds))
                        let combined = self.stateLock.withLock { state -> Double in
                            state.audioProgress = ap
                            return min(0.98, state.videoProgress * 0.25 + state.audioProgress * 0.75)
                        }
                        onProgress(combined)
                    } else {
                        let shouldLeave = self.stateLock.withLock { state -> Bool in
                            guard !state.audioFinished else { return false }
                            state.audioFinished = true
                            state.audioProgress = 1.0
                            return true
                        }
                        if shouldLeave {
                            self.audioInput.markAsFinished()
                            group.leave()
                        }
                        return
                    }
                }
            }

            group.notify(queue: DispatchQueue.global(qos: .userInitiated)) {
                let cancelled = self.stateLock.withLock { $0.cancelled }
                if cancelled {
                    continuation.resume(throwing: VideoExporterError.cancelled)
                } else if self.reader.status == .failed {
                    continuation.resume(throwing: VideoExporterError.readerFailed(
                        self.reader.error?.localizedDescription ?? "Unknown reader error."
                    ))
                } else if self.writer.status == .failed {
                    continuation.resume(throwing: VideoExporterError.writerFailed(
                        self.writer.error?.localizedDescription ?? "Unknown writer error."
                    ))
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
    }
}

public final class VideoExporter: Sendable {
    private let frameComposer: FrameComposer

    public init(frameComposer: FrameComposer = FrameComposer()) {
        self.frameComposer = frameComposer
    }

    public static func uniqueOutputURL(
        for audioURL: URL,
        destinationMode: OutputDestinationMode,
        customFolderURL: URL?,
        fileManager: FileManager = .default
    ) -> URL {
        let baseDirectory: URL
        switch destinationMode {
        case .sameAsSource:
            baseDirectory = audioURL.deletingLastPathComponent()
        case .customFolder:
            baseDirectory = customFolderURL ?? audioURL.deletingLastPathComponent()
        }

        let baseName = audioURL.deletingPathExtension().lastPathComponent
        var candidate = baseDirectory.appendingPathComponent("\(baseName).mp4")
        var counter = 1
        while fileManager.fileExists(atPath: candidate.path) {
            candidate = baseDirectory.appendingPathComponent("\(baseName) (\(counter)).mp4")
            counter += 1
        }
        return candidate
    }

    public func export(
        audioURL: URL,
        frameRequest: FrameCompositionRequest,
        targetBitrate: Int,
        outputURL: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> ExportResult {
        let startTime = CFAbsoluteTimeGetCurrent()

        if Task.isCancelled {
            throw VideoExporterError.cancelled
        }

        let directory = outputURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        // Pre-render the static frame once as a CVPixelBuffer before starting AVAssetWriter
        let pixelBuffer = try frameComposer.renderPixelBuffer(frameRequest)
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)

        let asset = AVURLAsset(url: audioURL)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        guard let audioTrack = audioTracks.first else {
            throw VideoExporterError.missingAudioTrack
        }

        let duration = try await asset.load(.duration)
        guard duration.isValid, duration.seconds.isFinite, duration.seconds > 0 else {
            throw VideoExporterError.invalidAudioDuration
        }

        let totalDurationSeconds = duration.seconds
        let totalVideoFrames = max(1, Int(ceil(totalDurationSeconds)))

        // Remove any stale file if caller passed a fresh path
        try? FileManager.default.removeItem(at: outputURL)

        let reader = try AVAssetReader(asset: asset)
        let readerOutputSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
        let readerOutput = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: readerOutputSettings)
        readerOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(readerOutput) else {
            throw VideoExporterError.readerFailed("Cannot configure PCM audio reader output.")
        }
        reader.add(readerOutput)

        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true

        let videoCompressionProperties: [String: Any] = [
            AVVideoAverageBitRateKey: targetBitrate,
            AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            AVVideoAllowFrameReorderingKey: false,
            AVVideoMaxKeyFrameIntervalKey: 5,
            AVVideoExpectedSourceFrameRateKey: 1
        ]
        let videoColorProperties: [String: Any] = [
            AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
            AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
            AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
        ]
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: videoCompressionProperties,
            AVVideoColorPropertiesKey: videoColorProperties
        ]
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = false

        let sourcePixelBufferAttributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height
        ]
        let pixelBufferAdaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: videoInput,
            sourcePixelBufferAttributes: sourcePixelBufferAttributes
        )

        let audioSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 320_000
        ]
        let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
        audioInput.expectsMediaDataInRealTime = false

        guard writer.canAdd(videoInput), writer.canAdd(audioInput) else {
            throw VideoExporterError.writerFailed("Cannot attach H.264 / AAC inputs to MP4 writer.")
        }
        writer.add(videoInput)
        writer.add(audioInput)

        guard writer.startWriting() else {
            throw VideoExporterError.writerFailed(writer.error?.localizedDescription ?? "Unknown writer startup error.")
        }
        writer.startSession(atSourceTime: .zero)

        guard reader.startReading() else {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: outputURL)
            throw VideoExporterError.readerFailed(reader.error?.localizedDescription ?? "Unknown reader startup error.")
        }

        let session = ActiveExportSession(
            reader: reader,
            readerOutput: readerOutput,
            writer: writer,
            videoInput: videoInput,
            pixelBufferAdaptor: pixelBufferAdaptor,
            audioInput: audioInput,
            pixelBuffer: pixelBuffer,
            totalDurationSeconds: totalDurationSeconds,
            totalVideoFrames: totalVideoFrames
        )

        do {
            try await withTaskCancellationHandler {
                try await session.run(onProgress: onProgress)
            } onCancel: {
                session.cancel()
            }

            session.writer.endSession(atSourceTime: duration)
            await session.writer.finishWriting()

            if session.writer.status == .failed {
                throw VideoExporterError.writerFailed(session.writer.error?.localizedDescription ?? "Failed finalizing MP4.")
            }
            if session.writer.status == .cancelled || Task.isCancelled {
                throw VideoExporterError.cancelled
            }

            onProgress(1.0)

            let fileSize = (try? FileManager.default.attributesOfItem(atPath: outputURL.path)[.size] as? Int64) ?? 0
            let elapsed = CFAbsoluteTimeGetCurrent() - startTime
            return ExportResult(outputURL: outputURL, elapsedSeconds: elapsed, fileSizeBytes: fileSize)
        } catch {
            session.reader.cancelReading()
            if session.writer.status == .writing {
                session.writer.cancelWriting()
            }
            try? FileManager.default.removeItem(at: outputURL)
            throw error
        }
    }
}
