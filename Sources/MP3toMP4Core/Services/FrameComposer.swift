import AppKit
import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreVideo
import Foundation

public struct FrameCompositionRequest: Sendable, Equatable {
    public let imageSource: CoverImageSource
    public let size: CGSize
    public let framingMode: FramingMode
    public let blurIntensity: Double
    public let fitColorMode: FitColorMode
    public let customColor: RGBAColor
    public let showTextOverlay: Bool
    public let overlayPosition: OverlayPosition
    public let title: String
    public let artist: String

    public init(
        imageSource: CoverImageSource,
        size: CGSize,
        framingMode: FramingMode = .blurredAmbient,
        blurIntensity: Double = 0.55,
        fitColorMode: FitColorMode = .autoSampled,
        customColor: RGBAColor = .black,
        showTextOverlay: Bool = false,
        overlayPosition: OverlayPosition = .bottomLeft,
        title: String = "",
        artist: String = ""
    ) {
        self.imageSource = imageSource
        self.size = size
        self.framingMode = framingMode
        self.blurIntensity = blurIntensity
        self.fitColorMode = fitColorMode
        self.customColor = customColor
        self.showTextOverlay = showTextOverlay
        self.overlayPosition = overlayPosition
        self.title = title
        self.artist = artist
    }
}

public enum FrameComposerError: LocalizedError, Sendable {
    case invalidDimensions
    case failedToLoadImage
    case failedToCreateGraphicsContext
    case failedToRenderOutputImage
    case failedToCreatePixelBuffer(CVReturn)

    public var errorDescription: String? {
        switch self {
        case .invalidDimensions:
            return "Output frame dimensions must be positive."
        case .failedToLoadImage:
            return "Could not decode the selected cover image."
        case .failedToCreateGraphicsContext:
            return "Failed to initialize CoreGraphics rendering context."
        case .failedToRenderOutputImage:
            return "Failed to render final video frame image."
        case .failedToCreatePixelBuffer(let status):
            return "Failed to allocate video pixel buffer (code \(status))."
        }
    }
}

public final class FrameComposer: Sendable {
    private static let srgbColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let sharedCIContext = CIContext(options: [
        .workingColorSpace: srgbColorSpace,
        .outputColorSpace: srgbColorSpace
    ])

    public init() {}

    public func renderCGImage(_ request: FrameCompositionRequest) throws -> CGImage {
        let width = Int(request.size.width.rounded())
        let height = Int(request.size.height.rounded())
        guard width > 0, height > 0 else {
            throw FrameComposerError.invalidDimensions
        }

        let sourceCI = try loadCIImage(from: request.imageSource)
        let canvasRect = CGRect(x: 0, y: 0, width: width, height: height)

        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: Self.srgbColorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else {
            throw FrameComposerError.failedToCreateGraphicsContext
        }

        context.interpolationQuality = .high

        switch request.framingMode {
        case .blurredAmbient:
            drawBlurredAmbientBackground(
                sourceCI: sourceCI,
                canvasRect: canvasRect,
                blurIntensity: request.blurIntensity,
                in: context
            )
            drawCenteredCover(
                sourceCI: sourceCI,
                canvasRect: canvasRect,
                hasOverlay: request.showTextOverlay && (!request.title.isEmpty || !request.artist.isEmpty),
                withShadowAndRadius: true,
                in: context
            )

        case .fitColor:
            let bgColor = resolveFitBackgroundColor(sourceCI: sourceCI, request: request)
            context.setFillColor(bgColor)
            context.fill(canvasRect)
            drawCenteredCover(
                sourceCI: sourceCI,
                canvasRect: canvasRect,
                hasOverlay: request.showTextOverlay && (!request.title.isEmpty || !request.artist.isEmpty),
                withShadowAndRadius: false,
                in: context
            )

        case .cropFill:
            if let fillImage = renderAspectFillCGImage(sourceCI: sourceCI, targetRect: canvasRect) {
                context.draw(fillImage, in: canvasRect)
            }
        }

        let trimmedTitle = request.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedArtist = request.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        if request.showTextOverlay && (!trimmedTitle.isEmpty || !trimmedArtist.isEmpty) {
            drawTextOverlay(
                title: trimmedTitle,
                artist: trimmedArtist,
                position: request.overlayPosition,
                canvasRect: canvasRect,
                in: context
            )
        }

        guard let outputImage = context.makeImage() else {
            throw FrameComposerError.failedToRenderOutputImage
        }
        return outputImage
    }

    public func renderPixelBuffer(_ request: FrameCompositionRequest) throws -> CVPixelBuffer {
        let cgImage = try renderCGImage(request)
        let width = cgImage.width
        let height = cgImage.height

        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any]
        ]

        var pixelBufferOut: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            attrs as CFDictionary,
            &pixelBufferOut
        )

        guard status == kCVReturnSuccess, let pixelBuffer = pixelBufferOut else {
            throw FrameComposerError.failedToCreatePixelBuffer(status)
        }

        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer),
              let context = CGContext(
                data: baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
                space: Self.srgbColorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
              ) else {
            throw FrameComposerError.failedToCreateGraphicsContext
        }

        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        return pixelBuffer
    }

    // MARK: - Private Rendering Helpers

    private func loadCIImage(from source: CoverImageSource) throws -> CIImage {
        let options: [CIImageOption: Any] = [.applyOrientationProperty: true]
        let loaded: CIImage?
        switch source {
        case .url(let url):
            loaded = CIImage(contentsOf: url, options: options)
        case .data(let data):
            loaded = CIImage(data: data, options: options)
        }
        guard let image = loaded, image.extent.width > 0, image.extent.height > 0 else {
            throw FrameComposerError.failedToLoadImage
        }
        // Normalize origin to (0, 0)
        return image.transformed(by: CGAffineTransform(translationX: -image.extent.origin.x, y: -image.extent.origin.y))
    }

    private func drawBlurredAmbientBackground(
        sourceCI: CIImage,
        canvasRect: CGRect,
        blurIntensity: Double,
        in context: CGContext
    ) {
        let fillScaled = aspectFillCIImage(sourceCI, targetSize: canvasRect.size)
        let clamped = fillScaled.clampedToExtent()

        let maxDim = max(canvasRect.width, canvasRect.height)
        let clampedIntensity = min(max(blurIntensity, 0.05), 1.0)
        let radius = max(4.0, maxDim * 0.035 * clampedIntensity)

        let blurFilter = CIFilter.gaussianBlur()
        blurFilter.inputImage = clamped
        blurFilter.radius = Float(radius)

        let blurred = (blurFilter.outputImage ?? clamped).cropped(to: canvasRect)
        if let cgBlurred = Self.sharedCIContext.createCGImage(blurred, from: canvasRect) {
            context.draw(cgBlurred, in: canvasRect)
        }

        // Subtle dark scrim so the foreground artwork always pops cleanly
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.24))
        context.fill(canvasRect)
    }

    private func drawCenteredCover(
        sourceCI: CIImage,
        canvasRect: CGRect,
        hasOverlay: Bool,
        withShadowAndRadius: Bool,
        in context: CGContext
    ) {
        let srcSize = sourceCI.extent.size
        guard srcSize.width > 0, srcSize.height > 0 else { return }

        let paddingRatio: CGFloat = withShadowAndRadius ? 0.105 : 0.0
        let bottomReserve: CGFloat = hasOverlay ? canvasRect.height * 0.14 : 0
        let availableWidth = canvasRect.width * (1.0 - paddingRatio * 2.0)
        let availableHeight = (canvasRect.height - bottomReserve) * (1.0 - paddingRatio * 2.0)

        let scale = min(availableWidth / srcSize.width, availableHeight / srcSize.height)
        let drawWidth = srcSize.width * scale
        let drawHeight = srcSize.height * scale

        let originX = (canvasRect.width - drawWidth) * 0.5
        // In CoreGraphics non-flipped coordinates, y=0 is bottom
        let verticalCenter = bottomReserve + (canvasRect.height - bottomReserve) * 0.5
        let originY = verticalCenter - drawHeight * 0.5
        let targetRect = CGRect(x: originX, y: originY, width: drawWidth, height: drawHeight)

        guard let coverCG = Self.sharedCIContext.createCGImage(sourceCI, from: sourceCI.extent) else {
            return
        }

        if withShadowAndRadius {
            let cornerRadius = min(drawWidth, drawHeight) * 0.018
            let clipPath = CGPath(
                roundedRect: targetRect,
                cornerWidth: cornerRadius,
                cornerHeight: cornerRadius,
                transform: nil
            )

            context.saveGState()
            context.setShadow(
                offset: CGSize(width: 0, height: -canvasRect.height * 0.014),
                blur: canvasRect.height * 0.045,
                color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.55)
            )
            // Draw opaque shadow silhouette first so shadow works even with clip
            context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1.0))
            context.addPath(clipPath)
            context.fillPath()
            context.restoreGState()

            context.saveGState()
            context.addPath(clipPath)
            context.clip()
            context.draw(coverCG, in: targetRect)
            context.restoreGState()
        } else {
            context.draw(coverCG, in: targetRect)
        }
    }

    private func renderAspectFillCGImage(sourceCI: CIImage, targetRect: CGRect) -> CGImage? {
        let filled = aspectFillCIImage(sourceCI, targetSize: targetRect.size).cropped(to: targetRect)
        return Self.sharedCIContext.createCGImage(filled, from: targetRect)
    }

    private func aspectFillCIImage(_ sourceCI: CIImage, targetSize: CGSize) -> CIImage {
        let srcSize = sourceCI.extent.size
        let scale = max(targetSize.width / srcSize.width, targetSize.height / srcSize.height)
        let scaledWidth = srcSize.width * scale
        let scaledHeight = srcSize.height * scale
        let offsetX = (targetSize.width - scaledWidth) * 0.5
        let offsetY = (targetSize.height - scaledHeight) * 0.5

        let transform = CGAffineTransform(translationX: offsetX, y: offsetY)
            .scaledBy(x: scale, y: scale)
        return sourceCI.transformed(by: transform)
    }

    private func resolveFitBackgroundColor(sourceCI: CIImage, request: FrameCompositionRequest) -> CGColor {
        switch request.fitColorMode {
        case .black:
            return RGBAColor.black.cgColor
        case .custom:
            return request.customColor.cgColor
        case .autoSampled:
            return sampledDominantColor(from: sourceCI)
        }
    }

    private func sampledDominantColor(from image: CIImage) -> CGColor {
        let filter = CIFilter.areaAverage()
        filter.inputImage = image
        filter.extent = image.extent

        guard let output = filter.outputImage else {
            return RGBAColor.black.cgColor
        }

        var bitmap = [UInt8](repeating: 0, count: 4)
        Self.sharedCIContext.render(
            output,
            toBitmap: &bitmap,
            rowBytes: 4,
            bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
            format: .RGBA8,
            colorSpace: Self.srgbColorSpace
        )

        // Slightly deepen the sampled color so it frames bright album art gracefully
        let r = Double(bitmap[0]) / 255.0 * 0.55
        let g = Double(bitmap[1]) / 255.0 * 0.55
        let b = Double(bitmap[2]) / 255.0 * 0.55
        return CGColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }

    private func drawTextOverlay(
        title: String,
        artist: String,
        position: OverlayPosition,
        canvasRect: CGRect,
        in context: CGContext
    ) {
        // Bottom gradient scrim for legible white typography
        let scrimHeight = canvasRect.height * 0.30
        let colors = [
            CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.78),
            CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.0)
        ] as CFArray
        if let gradient = CGGradient(colorsSpace: Self.srgbColorSpace, colors: colors, locations: [0.0, 1.0]) {
            context.saveGState()
            context.drawLinearGradient(
                gradient,
                start: CGPoint(x: 0, y: 0),
                end: CGPoint(x: 0, y: scrimHeight),
                options: []
            )
            context.restoreGState()
        }

        let horizontalPadding = canvasRect.width * 0.055
        let bottomPadding = canvasRect.height * 0.05
        let maxTextWidth = canvasRect.width - horizontalPadding * 2.0

        let titleFontSize = max(20.0, canvasRect.height * 0.042)
        let artistFontSize = max(14.0, canvasRect.height * 0.026)

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = (position == .bottomCenter) ? .center : .left
        paragraph.lineBreakMode = .byTruncatingTail

        let shadow = NSShadow()
        shadow.shadowColor = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.65)
        shadow.shadowOffset = NSSize(width: 0, height: -2)
        shadow.shadowBlurRadius = max(4.0, canvasRect.height * 0.008)

        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: titleFontSize, weight: .bold),
            .foregroundColor: NSColor.white,
            .paragraphStyle: paragraph,
            .shadow: shadow
        ]
        let artistAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: artistFontSize, weight: .medium),
            .foregroundColor: NSColor(white: 1.0, alpha: 0.85),
            .paragraphStyle: paragraph,
            .shadow: shadow
        ]

        let combined = NSMutableAttributedString()
        if !title.isEmpty {
            combined.append(NSAttributedString(string: title, attributes: titleAttrs))
        }
        if !artist.isEmpty {
            if combined.length > 0 {
                combined.append(NSAttributedString(string: "\n", attributes: titleAttrs))
            }
            combined.append(NSAttributedString(string: artist, attributes: artistAttrs))
        }

        let measuredBounds = combined.boundingRect(
            with: CGSize(width: maxTextWidth, height: canvasRect.height * 0.25),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )

        let drawRect = CGRect(
            x: horizontalPadding,
            y: bottomPadding,
            width: maxTextWidth,
            height: ceil(measuredBounds.height)
        )

        context.saveGState()
        let nsContext = NSGraphicsContext(cgContext: context, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsContext
        combined.draw(with: drawRect, options: [.usesLineFragmentOrigin, .usesFontLeading])
        NSGraphicsContext.restoreGraphicsState()
        context.restoreGState()
    }
}
