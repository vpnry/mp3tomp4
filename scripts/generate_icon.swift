#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("Usage: generate_icon.swift <output.iconset>\n", stderr)
    exit(1)
}

let iconsetURL = URL(fileURLWithPath: args[1])
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

func renderIcon(size: Int) -> Data? {
    let s = CGFloat(size)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    guard let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = nsCtx
    let ctx = nsCtx.cgContext

    let rect = CGRect(x: 0, y: 0, width: s, height: s)
    let inset = s * 0.06
    let cardRect = rect.insetBy(dx: inset, dy: inset)
    let corner = s * 0.21
    let squircle = CGPath(roundedRect: cardRect, cornerWidth: corner, cornerHeight: corner, transform: nil)
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    // 1. Deep midnight-ocean squircle base
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    let bgColors = [
        CGColor(srgbRed: 0.043, green: 0.086, blue: 0.157, alpha: 1.0), // #0B1628
        CGColor(srgbRed: 0.067, green: 0.133, blue: 0.251, alpha: 1.0), // #112240
        CGColor(srgbRed: 0.035, green: 0.067, blue: 0.122, alpha: 1.0)  // #09111F
    ] as CFArray
    if let bgGrad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.48, 1.0]) {
        ctx.drawLinearGradient(
            bgGrad,
            start: CGPoint(x: cardRect.minX, y: cardRect.maxY),
            end: CGPoint(x: cardRect.maxX, y: cardRect.minY),
            options: []
        )
    }

    // Subtle atmospheric radial highlight behind the video frame
    let ambientColors = [
        CGColor(srgbRed: 0.14, green: 0.56, blue: 0.78, alpha: 0.28),
        CGColor(srgbRed: 0.14, green: 0.56, blue: 0.78, alpha: 0.0)
    ] as CFArray
    if let ambientGrad = CGGradient(colorsSpace: colorSpace, colors: ambientColors, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(
            ambientGrad,
            startCenter: CGPoint(x: s * 0.5, y: s * 0.52),
            startRadius: 0,
            endCenter: CGPoint(x: s * 0.5, y: s * 0.52),
            endRadius: s * 0.48,
            options: []
        )
    }

    // 2. Centered 16:9 widescreen filmstrip/video frame
    let frameW = s * 0.72
    let frameH = frameW * (9.0 / 16.0)
    let frameRect = CGRect(
        x: (s - frameW) * 0.5,
        y: (s - frameH) * 0.5,
        width: frameW,
        height: frameH
    )
    let frameCorner = s * 0.055
    let framePath = CGPath(
        roundedRect: frameRect,
        cornerWidth: frameCorner,
        cornerHeight: frameCorner,
        transform: nil
    )

    // Soft drop shadow for the video card
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.025),
        blur: s * 0.065,
        color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.65)
    )
    ctx.setFillColor(CGColor(srgbRed: 0.06, green: 0.09, blue: 0.16, alpha: 1.0))
    ctx.addPath(framePath)
    ctx.fillPath()
    ctx.restoreGState()

    // Inner artwork + filmstrip sprocket bars clipped inside the 16:9 frame
    ctx.saveGState()
    ctx.addPath(framePath)
    ctx.clip()

    // Outer dark filmstrip rails on left and right
    ctx.setFillColor(CGColor(srgbRed: 0.05, green: 0.08, blue: 0.14, alpha: 1.0))
    ctx.fill(frameRect)

    let railWidth = frameW * 0.115
    let artRect = CGRect(
        x: frameRect.minX + railWidth,
        y: frameRect.minY,
        width: frameW - railWidth * 2.0,
        height: frameH
    )

    // Vibrant original cover-art gradient inside the center aperture (teal -> cerulean -> warm amber)
    ctx.saveGState()
    ctx.clip(to: artRect)

    let artColors = [
        CGColor(srgbRed: 0.05, green: 0.56, blue: 0.58, alpha: 1.0), // deep teal
        CGColor(srgbRed: 0.13, green: 0.44, blue: 0.85, alpha: 1.0), // cerulean blue
        CGColor(srgbRed: 0.94, green: 0.57, blue: 0.20, alpha: 1.0)  // warm amber sunset
    ] as CFArray
    if let artGrad = CGGradient(colorsSpace: colorSpace, colors: artColors, locations: [0.0, 0.52, 1.0]) {
        ctx.drawLinearGradient(
            artGrad,
            start: CGPoint(x: artRect.minX, y: artRect.maxY),
            end: CGPoint(x: artRect.maxX, y: artRect.minY),
            options: []
        )
    }

    // Subtle warm sun/glow orb inside lower-right of artwork for depth
    let orbColors = [
        CGColor(srgbRed: 1.0, green: 0.84, blue: 0.45, alpha: 0.55),
        CGColor(srgbRed: 1.0, green: 0.65, blue: 0.25, alpha: 0.0)
    ] as CFArray
    if let orbGrad = CGGradient(colorsSpace: colorSpace, colors: orbColors, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(
            orbGrad,
            startCenter: CGPoint(x: artRect.maxX - artRect.width * 0.22, y: artRect.minY + artRect.height * 0.26),
            startRadius: 0,
            endCenter: CGPoint(x: artRect.maxX - artRect.width * 0.22, y: artRect.minY + artRect.height * 0.26),
            endRadius: artRect.width * 0.42,
            options: []
        )
    }

    // Subtle dark scrim across center so the equalizer bars pop crisply
    ctx.setFillColor(CGColor(srgbRed: 0.02, green: 0.06, blue: 0.14, alpha: 0.22))
    ctx.fill(artRect)
    ctx.restoreGState()

    // Filmstrip sprocket holes along left & right rails (3 per side)
    let holeW = railWidth * 0.48
    let holeH = frameH * 0.17
    let holeCorner = max(1.0, holeW * 0.25)
    let leftHoleX = frameRect.minX + (railWidth - holeW) * 0.5
    let rightHoleX = frameRect.maxX - railWidth + (railWidth - holeW) * 0.5
    let holeCentersY: [CGFloat] = [0.22, 0.50, 0.78]

    ctx.setFillColor(CGColor(srgbRed: 0.76, green: 0.88, blue: 0.98, alpha: 0.34))
    for cyFrac in holeCentersY {
        let hy = frameRect.minY + frameH * cyFrac - holeH * 0.5
        for hx in [leftHoleX, rightHoleX] {
            let holeRect = CGRect(x: hx, y: hy, width: holeW, height: holeH)
            let holePath = CGPath(roundedRect: holeRect, cornerWidth: holeCorner, cornerHeight: holeCorner, transform: nil)
            ctx.addPath(holePath)
            ctx.fillPath()
        }
    }

    // Subtle vertical dividers between rails and cover artwork
    ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.18))
    let sepW = max(1.0, s * 0.004)
    ctx.fill(CGRect(x: artRect.minX, y: frameRect.minY, width: sepW, height: frameH))
    ctx.fill(CGRect(x: artRect.maxX - sepW, y: frameRect.minY, width: sepW, height: frameH))

    ctx.restoreGState()

    // Crisp glass border around 16:9 video frame
    ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.32))
    ctx.setLineWidth(max(1.0, s * 0.010))
    ctx.addPath(framePath)
    ctx.strokePath()

    // 3. Five crisp white symmetric audio waveform bars centered inside the artwork
    let barCount = 5
    let barHeights: [CGFloat] = [0.26, 0.48, 0.68, 0.48, 0.26]
    let barWidth = s * 0.036
    let barGap = s * 0.028
    let totalBarsW = CGFloat(barCount) * barWidth + CGFloat(barCount - 1) * barGap
    let startX = s * 0.5 - totalBarsW * 0.5
    let centerY = s * 0.5

    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.012),
        blur: s * 0.03,
        color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.42)
    )
    ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.96))

    for i in 0..<barCount {
        let bh = frameH * barHeights[i]
        let bx = startX + CGFloat(i) * (barWidth + barGap)
        let by = centerY - bh * 0.5
        let barRect = CGRect(x: bx, y: by, width: barWidth, height: bh)
        let barPath = CGPath(roundedRect: barRect, cornerWidth: barWidth * 0.5, cornerHeight: barWidth * 0.5, transform: nil)
        ctx.addPath(barPath)
        ctx.fillPath()
    }
    ctx.restoreGState()

    // 4. Outer glass rim on squircle
    ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.16))
    ctx.setLineWidth(max(1.0, s * 0.012))
    ctx.addPath(squircle)
    ctx.strokePath()

    ctx.restoreGState()
    NSGraphicsContext.restoreGraphicsState()

    return rep.representation(using: .png, properties: [:])
}

let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in sizes {
    guard let data = renderIcon(size: px) else {
        fputs("Failed rendering \(filename)\n", stderr)
        exit(1)
    }
    try data.write(to: iconsetURL.appendingPathComponent(filename))
}
print("Generated iconset at \(iconsetURL.path)")
