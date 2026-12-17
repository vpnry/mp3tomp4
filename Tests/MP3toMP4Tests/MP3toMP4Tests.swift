import AVFoundation
import AppKit
import CoreGraphics
import CoreVideo
import Foundation
@testable import MP3toMP4Core
import Testing

@Suite("MP3toMP4 Tests")
struct MP3toMP4Tests {
    private static let ffmpegURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
    private static let ffprobeURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffprobe")

    // MARK: - Helpers

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MP3toMP4Tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func createTestImage(at url: URL, width: Int, height: Int, color: NSColor) throws {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            throw NSError(domain: "Test", code: 1)
        }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        color.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()

        // Draw an inner distinct rectangle so we verify center artwork renders
        NSColor.systemYellow.setFill()
        NSRect(
            x: Double(width) * 0.25,
            y: Double(height) * 0.25,
            width: Double(width) * 0.5,
            height: Double(height) * 0.5
        ).fill()
        NSGraphicsContext.restoreGraphicsState()

        let data: Data?
        if url.pathExtension.lowercased() == "png" {
            data = rep.representation(using: .png, properties: [:])
        } else {
            data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.9])
        }
        try data?.write(to: url)
    }

    private func runProcess(_ executable: URL, arguments: [String]) throws -> (status: Int32, stdout: String, stderr: String) {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        try process.run()
        process.waitUntilExit()

        let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        return (
            process.terminationStatus,
            String(data: outData, encoding: .utf8) ?? "",
            String(data: errData, encoding: .utf8) ?? ""
        )
    }

    // MARK: - Output Naming & Settings Tests

    @Test("Unique output URL auto-increments and supports custom folder")
    func uniqueOutputURL() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let sourceMP3 = dir.appendingPathComponent("Track.mp3")
        try Data().write(to: sourceMP3)

        let first = VideoExporter.uniqueOutputURL(
            for: sourceMP3,
            destinationMode: .sameAsSource,
            customFolderURL: nil
        )
        #expect(first.lastPathComponent == "Track.mp4")

        try Data().write(to: first)
        let second = VideoExporter.uniqueOutputURL(
            for: sourceMP3,
            destinationMode: .sameAsSource,
            customFolderURL: nil
        )
        #expect(second.lastPathComponent == "Track (1).mp4")

        try Data().write(to: second)
        let third = VideoExporter.uniqueOutputURL(
            for: sourceMP3,
            destinationMode: .sameAsSource,
            customFolderURL: nil
        )
        #expect(third.lastPathComponent == "Track (2).mp4")

        let customFolder = dir.appendingPathComponent("Exports")
        let customOut = VideoExporter.uniqueOutputURL(
            for: sourceMP3,
            destinationMode: .customFolder,
            customFolderURL: customFolder
        )
        #expect(customOut.deletingLastPathComponent().path == customFolder.path)
        #expect(customOut.lastPathComponent == "Track.mp4")
    }

    @Test("ExportSettings persists round-trip to UserDefaults")
    func settingsPersistence() {
        let suiteName = "MP3toMP4Tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let original = ExportSettings(
            useEmbeddedArtwork: false,
            resolution: .shorts1080,
            framingMode: .fitColor,
            blurIntensity: 0.72,
            fitColorMode: .custom,
            customColor: RGBAColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1.0),
            showTextOverlay: true,
            overlayPosition: .bottomCenter,
            outputDestinationMode: .customFolder,
            customOutputFolderPath: "/tmp/custom",
            sharedCoverPath: "/tmp/cover.png"
        )
        original.save(to: defaults)

        let loaded = ExportSettings.load(from: defaults)
        #expect(loaded == original)
    }

    // MARK: - FrameComposer Tests

    @Test("FrameComposer renders all framing modes, presets, and text overlays at exact dimensions")
    func frameComposerVariants() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let squareImg = dir.appendingPathComponent("square.png")
        let portraitImg = dir.appendingPathComponent("portrait.jpg")
        try createTestImage(at: squareImg, width: 800, height: 800, color: .systemIndigo)
        try createTestImage(at: portraitImg, width: 600, height: 1000, color: .systemTeal)

        let composer = FrameComposer()

        for preset in ResolutionPreset.allCases {
            for mode in FramingMode.allCases {
                let request = FrameCompositionRequest(
                    imageSource: .url(mode == .fitColor ? portraitImg : squareImg),
                    size: preset.size,
                    framingMode: mode,
                    blurIntensity: 0.6,
                    fitColorMode: .autoSampled,
                    customColor: .black,
                    showTextOverlay: true,
                    overlayPosition: .bottomLeft,
                    title: "Midnight Echoes",
                    artist: "Test Artist"
                )

                let cg = try composer.renderCGImage(request)
                #expect(cg.width == preset.width)
                #expect(cg.height == preset.height)
            }
        }

        let pbRequest = FrameCompositionRequest(
            imageSource: .url(squareImg),
            size: ResolutionPreset.hd1080.size,
            framingMode: .blurredAmbient,
            showTextOverlay: true,
            title: "Buffer Check",
            artist: "M4"
        )
        let pixelBuffer = try composer.renderPixelBuffer(pbRequest)
        #expect(CVPixelBufferGetWidth(pixelBuffer) == 1920)
        #expect(CVPixelBufferGetHeight(pixelBuffer) == 1080)
        #expect(CVPixelBufferGetPixelFormatType(pixelBuffer) == kCVPixelFormatType_32BGRA)
    }

    @Test("Cover priority and bottom text overlay pixel placement")
    func coverPriorityAndTextOverlay() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let blackImg = dir.appendingPathComponent("black.png")
        try createTestImage(at: blackImg, width: 400, height: 400, color: .black)

        let customURL = dir.appendingPathComponent("custom.png")
        let sharedURL = dir.appendingPathComponent("shared.png")
        let embeddedData = Data([1, 2, 3])
        let audioURL = dir.appendingPathComponent("song.mp3")

        var item = TrackItem(audioURL: audioURL, title: "Song", embeddedArtworkData: embeddedData, customCoverURL: customURL)
        #expect(item.effectiveCoverSource(sharedCoverURL: sharedURL, useEmbeddedArtwork: true) == .custom(customURL))

        item.customCoverURL = nil
        #expect(item.effectiveCoverSource(sharedCoverURL: sharedURL, useEmbeddedArtwork: true) == .embedded(embeddedData))
        #expect(item.effectiveCoverSource(sharedCoverURL: sharedURL, useEmbeddedArtwork: false) == .shared(sharedURL))
        #expect(item.effectiveCoverSource(sharedCoverURL: nil, useEmbeddedArtwork: false) == .none)

        // Render a solid black Fit Color frame WITH text overlay and check bottom region has bright white pixels
        let composer = FrameComposer()
        let cg = try composer.renderCGImage(FrameCompositionRequest(
            imageSource: .url(blackImg),
            size: CGSize(width: 1280, height: 720),
            framingMode: .fitColor,
            fitColorMode: .black,
            showTextOverlay: true,
            overlayPosition: .bottomLeft,
            title: "Visible Bottom Title",
            artist: "Visible Artist"
        ))

        let rep = NSBitmapImageRep(cgImage: cg)
        var brightPixelsInBottom = 0
        // NSBitmapImageRep pixel y=0 is top; bottom 30% is y in 500..<720
        for y in 500..<720 {
            for x in 40..<600 {
                if let c = rep.colorAt(x: x, y: y), c.brightnessComponent > 0.8 {
                    brightPixelsInBottom += 1
                }
            }
        }
        #expect(brightPixelsInBottom > 50, "Expected visible white text pixels in bottom overlay region")
    }

    // MARK: - End-to-End Integration Tests (Metadata + Export + ffprobe Verification)

    @Test("AudioMetadataLoader reads ID3 tags and VideoExporter produces valid MP4")
    func endToEndExportStereoAndMono() async throws {
        guard FileManager.default.fileExists(atPath: Self.ffmpegURL.path),
              FileManager.default.fileExists(atPath: Self.ffprobeURL.path) else {
            Issue.record("ffmpeg/ffprobe missing at /opt/homebrew/bin; cannot generate audio test fixtures.")
            return
        }

        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let coverJPG = dir.appendingPathComponent("cover.jpg")
        try createTestImage(at: coverJPG, width: 1000, height: 1000, color: .systemPurple)

        // 1. Stereo MP3 (3s) with ID3 title, artist, and embedded JPEG artwork
        let stereoMP3 = dir.appendingPathComponent("stereo_tagged.mp3")
        let genStereo = try runProcess(Self.ffmpegURL, arguments: [
            "-y",
            "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=44100:duration=3",
            "-i", coverJPG.path,
            "-map", "0:a", "-map", "1:v",
            "-c:a", "libmp3lame", "-b:a", "192k", "-ac", "2",
            "-c:v", "mjpeg", "-disposition:v:0", "attached_pic",
            "-metadata", "title=Neon Horizon",
            "-metadata", "artist=Synth Pilot",
            "-metadata", "album=Night Drive",
            stereoMP3.path
        ])
        #expect(genStereo.status == 0, "ffmpeg fixture creation failed: \(genStereo.stderr)")

        // Verify metadata extraction
        let loader = AudioMetadataLoader()
        let meta = try await loader.load(from: stereoMP3)
        #expect(meta.title == "Neon Horizon")
        #expect(meta.artist == "Synth Pilot")
        #expect(meta.album == "Night Drive")
        #expect(abs(meta.duration - 3.0) < 0.3)
        #expect(meta.artworkData != nil)
        #expect((meta.artworkData?.count ?? 0) > 100)

        // Export stereo MP3 using embedded artwork + text overlay at 1080p
        let exporter = VideoExporter()
        let stereoOut = dir.appendingPathComponent("stereo_out.mp4")
        let stereoRequest = FrameCompositionRequest(
            imageSource: .data(meta.artworkData!),
            size: ResolutionPreset.hd1080.size,
            framingMode: .blurredAmbient,
            blurIntensity: 0.55,
            showTextOverlay: true,
            overlayPosition: .bottomLeft,
            title: meta.title,
            artist: meta.artist
        )
        let stereoResult = try await exporter.export(
            audioURL: stereoMP3,
            frameRequest: stereoRequest,
            targetBitrate: ResolutionPreset.hd1080.targetBitrate,
            outputURL: stereoOut
        ) { _ in }

        #expect(FileManager.default.fileExists(atPath: stereoOut.path))
        #expect(stereoResult.fileSizeBytes > 10_000)

        try await verifyMP4(url: stereoOut, expectedWidth: 1920, expectedHeight: 1080, expectedDuration: meta.duration)

        // 2. Mono MP3 (2s, 44.1 kHz) without embedded artwork -> Shorts 9:16 with Fit Color
        let monoMP3 = dir.appendingPathComponent("mono_untagged.mp3")
        let genMono = try runProcess(Self.ffmpegURL, arguments: [
            "-y",
            "-f", "lavfi", "-i", "sine=frequency=523.25:sample_rate=44100:duration=2",
            "-c:a", "libmp3lame", "-b:a", "128k", "-ac", "1",
            monoMP3.path
        ])
        #expect(genMono.status == 0, "mono ffmpeg fixture failed: \(genMono.stderr)")

        let monoMeta = try await loader.load(from: monoMP3)
        #expect(monoMeta.title == "mono_untagged")
        #expect(monoMeta.artworkData == nil)

        let monoOut = dir.appendingPathComponent("mono_shorts.mp4")
        let monoRequest = FrameCompositionRequest(
            imageSource: .url(coverJPG),
            size: ResolutionPreset.shorts1080.size,
            framingMode: .fitColor,
            fitColorMode: .autoSampled,
            showTextOverlay: false
        )
        _ = try await exporter.export(
            audioURL: monoMP3,
            frameRequest: monoRequest,
            targetBitrate: ResolutionPreset.shorts1080.targetBitrate,
            outputURL: monoOut
        ) { _ in }

        try await verifyMP4(url: monoOut, expectedWidth: 1080, expectedHeight: 1920, expectedDuration: monoMeta.duration)
    }

    private func verifyMP4(
        url: URL,
        expectedWidth: Int,
        expectedHeight: Int,
        expectedDuration: TimeInterval
    ) async throws {
        // AVFoundation check
        let asset = AVURLAsset(url: url)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        let duration = try await asset.load(.duration)

        #expect(videoTracks.count == 1)
        #expect(audioTracks.count == 1)
        #expect(abs(duration.seconds - expectedDuration) < 0.5)

        let naturalSize = try await videoTracks[0].load(.naturalSize)
        #expect(Int(naturalSize.width.rounded()) == expectedWidth)
        #expect(Int(naturalSize.height.rounded()) == expectedHeight)

        // ffprobe stream metadata check
        let probe = try runProcess(Self.ffprobeURL, arguments: [
            "-v", "error",
            "-show_entries", "stream=codec_type,codec_name,width,height,channels,sample_rate",
            "-of", "json",
            url.path
        ])
        #expect(probe.status == 0, "ffprobe failed: \(probe.stderr)")
        #expect(probe.stdout.contains("\"codec_name\": \"h264\""))
        #expect(probe.stdout.contains("\"codec_name\": \"aac\""))
        #expect(probe.stdout.contains("\"width\": \(expectedWidth)"))
        #expect(probe.stdout.contains("\"height\": \(expectedHeight)"))
        #expect(probe.stdout.contains("\"channels\": 2"))
        #expect(probe.stdout.contains("\"sample_rate\": \"48000\""))

        // Full decode verification with ffmpeg
        let decodeCheck = try runProcess(Self.ffmpegURL, arguments: [
            "-v", "error",
            "-i", url.path,
            "-f", "null", "-"
        ])
        #expect(decodeCheck.status == 0, "ffmpeg decode failed: \(decodeCheck.stderr)")
        #expect(decodeCheck.stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
}
