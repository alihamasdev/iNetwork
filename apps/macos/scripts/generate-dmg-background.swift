#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

// Generates a 2x Retina (1320x800 @ 144 DPI = 660x400 pt) DMG installer background
// matching iNetwork's Apple Blue (#007AFF) identity.
// The radial glow fades completely to #FFFFFF before touching the left, right, or bottom
// edges so that even if opened inside a wider Finder window (e.g. via sidebar), there is
// no visible rectangular seam against Finder's #FFFFFF background canvas.

let args = CommandLine.arguments
let outputPath = args.count > 1 ? args[1] : "resources/dmg-background.png"

let logicalWidth: CGFloat = 660
let logicalHeight: CGFloat = 400
let scale: CGFloat = 2.0
let pixelWidth = Int(logicalWidth * scale)
let pixelHeight = Int(logicalHeight * scale)

guard let bitmapRep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: pixelWidth,
    pixelsHigh: pixelHeight,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    fputs("Failed to allocate bitmap\n", stderr)
    exit(1)
}

bitmapRep.size = NSSize(width: logicalWidth, height: logicalHeight)

guard let nsContext = NSGraphicsContext(bitmapImageRep: bitmapRep) else {
    fputs("Failed to create NSGraphicsContext\n", stderr)
    exit(1)
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = nsContext
let ctx = nsContext.cgContext
ctx.setAllowsAntialiasing(true)
ctx.setShouldAntialias(true)

// Standard AppKit bottom-left origin in logical points (660x400)
// 1. Solid pure white base (#FFFFFF) matching .DS_Store icvp backgroundColor (1, 1, 1)
ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
ctx.fill(CGRect(x: 0, y: 0, width: logicalWidth, height: logicalHeight))

// 2. Soft top-center Apple Blue radial glow that fades completely to white well inside bounds
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let glowColors = [
    CGColor(srgbRed: 0.0, green: 0.478, blue: 1.0, alpha: 0.11),
    CGColor(srgbRed: 0.0, green: 0.478, blue: 1.0, alpha: 0.035),
    CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.0)
] as CFArray
let glowLocations: [CGFloat] = [0.0, 0.52, 1.0]

if let gradient = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: glowLocations) {
    ctx.saveGState()
    // Elliptical glow centered near top-center, fading completely to transparent before left/right/bottom edges
    ctx.translateBy(x: logicalWidth / 2, y: logicalHeight - 36)
    ctx.scaleBy(x: 1.35, y: 0.72)
    ctx.drawRadialGradient(
        gradient,
        startCenter: .zero,
        startRadius: 0,
        endCenter: .zero,
        endRadius: 230,
        options: []
    )
    ctx.restoreGState()
}

// 3. Title & Subtitle centered at top (AppKit y = logicalHeight - topOffset - height)
let titleStyle = NSMutableParagraphStyle()
titleStyle.alignment = .center

let titleText = NSAttributedString(
    string: "iNetwork",
    attributes: [
        .font: NSFont.systemFont(ofSize: 26, weight: .bold),
        .foregroundColor: NSColor(srgbRed: 0.07, green: 0.09, blue: 0.13, alpha: 1.0),
        .paragraphStyle: titleStyle
    ]
)
titleText.draw(in: CGRect(x: 0, y: logicalHeight - 36 - 36, width: logicalWidth, height: 36))

let subtitleText = NSAttributedString(
    string: "Drag the app into Applications to install",
    attributes: [
        .font: NSFont.systemFont(ofSize: 13.5, weight: .regular),
        .foregroundColor: NSColor(srgbRed: 0.40, green: 0.44, blue: 0.50, alpha: 1.0),
        .paragraphStyle: titleStyle
    ]
)
subtitleText.draw(in: CGRect(x: 0, y: logicalHeight - 74 - 24, width: logicalWidth, height: 24))

// 4. Curved dashed arrow in the center pointing from iNetwork.app (top-down y=220 -> bottom-up y=180)
let arrowColor = NSColor(srgbRed: 0.0, green: 0.478, blue: 1.0, alpha: 0.78).cgColor
ctx.saveGState()
ctx.setStrokeColor(arrowColor)
ctx.setLineWidth(2.6)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)

let startPoint = CGPoint(x: 268, y: logicalHeight - 222)
let endPoint = CGPoint(x: 392, y: logicalHeight - 222)
let controlPoint = CGPoint(x: 330, y: logicalHeight - 184)

ctx.setLineDash(phase: 0, lengths: [7, 7])
ctx.beginPath()
ctx.move(to: startPoint)
ctx.addQuadCurve(to: endPoint, control: controlPoint)
ctx.strokePath()

// Solid arrowhead aligned with curve tangent at endPoint
ctx.setLineDash(phase: 0, lengths: [])
let dx = endPoint.x - controlPoint.x
let dy = endPoint.y - controlPoint.y
let angle = atan2(dy, dx)
let headLength: CGFloat = 11.5
let headSpread: CGFloat = .pi / 5.2

let wing1 = CGPoint(
    x: endPoint.x - headLength * cos(angle - headSpread),
    y: endPoint.y - headLength * sin(angle - headSpread)
)
let wing2 = CGPoint(
    x: endPoint.x - headLength * cos(angle + headSpread),
    y: endPoint.y - headLength * sin(angle + headSpread)
)

ctx.beginPath()
ctx.move(to: wing1)
ctx.addLine(to: endPoint)
ctx.addLine(to: wing2)
ctx.strokePath()
ctx.restoreGState()

NSGraphicsContext.restoreGraphicsState()

guard let pngData = bitmapRep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode PNG\n", stderr)
    exit(1)
}

let outURL = URL(fileURLWithPath: outputPath)
try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
try pngData.write(to: outURL)
print("Generated DMG background: \(outputPath) (\(pixelWidth)x\(pixelHeight) @ 2x)")
