#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

// Generates a 1024x1024 macOS squircle icon + .icns bundle for iland using CoreGraphics.
let args = CommandLine.arguments
let rootDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let outputICNS = args.count > 1
    ? URL(fileURLWithPath: args[1])
    : rootDir.appendingPathComponent("Assets/AppIcon.icns")
let previewPNG = args.count > 2
    ? URL(fileURLWithPath: args[2])
    : nil

let tempIconset = FileManager.default.temporaryDirectory
    .appendingPathComponent("iland-AppIcon-\(UUID().uuidString).iconset", isDirectory: true)

try FileManager.default.createDirectory(at: tempIconset, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: outputICNS.deletingLastPathComponent(), withIntermediateDirectories: true)

func renderIconImage(pixelSize: Int) -> NSBitmapImageRep {
    let size = CGFloat(pixelSize)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: size, height: size)

    NSGraphicsContext.saveGraphicsState()
    let nsCtx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = nsCtx
    let ctx = nsCtx.cgContext

    ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))

    let s = size / 1024.0
    ctx.scaleBy(x: s, y: s)

    // macOS Big Sur / Sequoia icon safe inset (~100pt each side in 1024 canvas -> 824x824)
    let tileRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let corner: CGFloat = 186

    func squirclePath(in rect: CGRect, radius: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.addRoundedRect(in: rect, cornerWidth: radius, cornerHeight: radius)
        return p
    }

    // Soft outer drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 34, color: NSColor.black.withAlphaComponent(0.45).cgColor)
    ctx.addPath(squirclePath(in: tileRect, radius: corner))
    ctx.setFillColor(NSColor(red: 0.05, green: 0.06, blue: 0.09, alpha: 1.0).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Clip to squircle tile
    ctx.saveGState()
    ctx.addPath(squirclePath(in: tileRect, radius: corner))
    ctx.clip()

    // Background deep gradient
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bgColors = [
        NSColor(red: 0.06, green: 0.07, blue: 0.11, alpha: 1.0).cgColor,
        NSColor(red: 0.12, green: 0.14, blue: 0.21, alpha: 1.0).cgColor,
        NSColor(red: 0.05, green: 0.06, blue: 0.09, alpha: 1.0).cgColor
    ] as CFArray
    if let bgGrad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.55, 1.0]) {
        ctx.drawLinearGradient(
            bgGrad,
            start: CGPoint(x: 512, y: 924),
            end: CGPoint(x: 512, y: 100),
            options: []
        )
    }

    // Subtle RGB ambient aura behind notch bar (CoreGraphics coords: origin bottom-left)
    let auraCenter = CGPoint(x: 512, y: 550)
    let auraColors = [
        NSColor(red: 0.45, green: 0.28, blue: 1.0, alpha: 0.45).cgColor,
        NSColor(red: 0.12, green: 0.78, blue: 0.98, alpha: 0.25).cgColor,
        NSColor.clear.cgColor
    ] as CFArray
    if let aura = CGGradient(colorsSpace: colorSpace, colors: auraColors, locations: [0.0, 0.45, 1.0]) {
        ctx.drawRadialGradient(
            aura,
            startCenter: auraCenter,
            startRadius: 20,
            endCenter: auraCenter,
            endRadius: 340,
            options: []
        )
    }

    // Center "iland" notch pill with multicolor RGB rim
    let pillRect = CGRect(x: 204, y: 446, width: 616, height: 158)
    let pillRadius: CGFloat = 79
    let pillPath = CGPath(roundedRect: pillRect, cornerWidth: pillRadius, cornerHeight: pillRadius, transform: nil)

    // RGB blurred glow around pill
    ctx.saveGState()
    let glowColors = [
        NSColor(red: 1.0, green: 0.24, blue: 0.42, alpha: 0.85).cgColor,
        NSColor(red: 1.0, green: 0.76, blue: 0.22, alpha: 0.85).cgColor,
        NSColor(red: 0.18, green: 0.92, blue: 0.58, alpha: 0.85).cgColor,
        NSColor(red: 0.18, green: 0.75, blue: 1.0, alpha: 0.85).cgColor,
        NSColor(red: 0.68, green: 0.36, blue: 1.0, alpha: 0.85).cgColor
    ] as CFArray
    if let rgbGrad = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 0.25, 0.5, 0.75, 1.0]) {
        ctx.saveGState()
        ctx.setLineWidth(18)
        // Outer glow stroke via shadow on the pill only
        ctx.setShadow(offset: .zero, blur: 36, color: NSColor(red: 0.35, green: 0.72, blue: 1.0, alpha: 0.85).cgColor)
        ctx.addPath(pillPath)
        ctx.setStrokeColor(NSColor(red: 0.48, green: 0.65, blue: 1.0, alpha: 0.8).cgColor)
        ctx.strokePath()
        ctx.restoreGState()

        // Gradient border stroke
        ctx.saveGState()
        let stroked = pillPath.copy(strokingWithWidth: 16, lineCap: .round, lineJoin: .round, miterLimit: 4)
        ctx.addPath(stroked)
        ctx.clip()
        ctx.drawLinearGradient(
            rgbGrad,
            start: CGPoint(x: pillRect.minX, y: pillRect.midY),
            end: CGPoint(x: pillRect.maxX, y: pillRect.midY),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
        ctx.restoreGState()
    }
    ctx.restoreGState()

    // Pure black island interior
    ctx.saveGState()
    ctx.addPath(pillPath)
    ctx.setFillColor(NSColor(red: 0.02, green: 0.02, blue: 0.03, alpha: 1.0).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Camera lens circle on left-center of notch pill
    let camOuter = CGRect(x: 484, y: 497, width: 56, height: 56)
    ctx.setFillColor(NSColor(red: 0.11, green: 0.13, blue: 0.19, alpha: 1.0).cgColor)
    ctx.fillEllipse(in: camOuter)
    let camInner = CGRect(x: 499, y: 512, width: 26, height: 26)
    ctx.setFillColor(NSColor(red: 0.16, green: 0.42, blue: 0.92, alpha: 0.75).cgColor)
    ctx.fillEllipse(in: camInner)

    // Left ambient dot (Emerald mic/call indicator)
    ctx.setFillColor(NSColor(red: 0.25, green: 0.88, blue: 0.56, alpha: 1.0).cgColor)
    ctx.fillEllipse(in: CGRect(x: 266, y: 510, width: 30, height: 30))

    // Right equalizer wave bars (Violet music indicator)
    let barColor = NSColor(red: 0.72, green: 0.52, blue: 1.0, alpha: 1.0).cgColor
    ctx.setFillColor(barColor)
    let barX: [CGFloat] = [696, 718, 740, 762]
    let barH: [CGFloat] = [30, 56, 38, 48]
    for (x, h) in zip(barX, barH) {
        let barRect = CGRect(x: x, y: 525 - h / 2, width: 12, height: h)
        let barPath = CGPath(roundedRect: barRect, cornerWidth: 6, cornerHeight: 6, transform: nil)
        ctx.addPath(barPath)
        ctx.fillPath()
    }

    // Subtle glass specular top rim on tile
    ctx.addPath(squirclePath(in: tileRect.insetBy(dx: 2, dy: 2), radius: corner - 2))
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.14).cgColor)
    ctx.setLineWidth(4)
    ctx.strokePath()

    ctx.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let sizes: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png")
]

for (px, filename) in sizes {
    let rep = renderIconImage(pixelSize: px)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        fputs("Failed to encode PNG \(filename)\n", stderr)
        exit(1)
    }
    try data.write(to: tempIconset.appendingPathComponent(filename))
    if px == 1024, let previewPNG {
        try data.write(to: previewPNG)
    }
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["--convert", "icns", tempIconset.path, "--output", outputICNS.path]
try proc.run()
proc.waitUntilExit()
try? FileManager.default.removeItem(at: tempIconset)

if proc.terminationStatus != 0 {
    fputs("iconutil failed with exit code \(proc.terminationStatus)\n", stderr)
    exit(proc.terminationStatus)
}
print("Generated \(outputICNS.path)")
