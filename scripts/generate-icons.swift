#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

// Generates a crisp 1024x1024 macOS app icon faithfully matching the Pocket Buddy concept
// (deep navy squircle, mint 3D-shaded pocket with inner rim, dark oval eyes, folded white document)
// and compiles it into AppIcon.icns via iconutil.

let arguments = CommandLine.arguments
let outputDir = arguments.count > 1 ? arguments[1] : "Sources/Pockit/Resources"
let fm = FileManager.default
let outputURL = URL(fileURLWithPath: outputDir, isDirectory: true)
try? fm.createDirectory(at: outputURL, withIntermediateDirectories: true)

func renderPocketBuddyImage(pixelSize: Int) -> CGImage {
    let s = CGFloat(pixelSize)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
    guard let ctx = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: bitmapInfo
    ) else {
        fatalError("Could not allocate CGContext")
    }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    // macOS icon safe inset (~10% padding for standard Big Sur/Sonoma/Sequoia squircle proportions)
    let inset = s * 0.088
    let iconRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = iconRect.width * 0.228

    // Drop shadow behind icon tile
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.018),
        blur: s * 0.036,
        color: NSColor(calibratedWhite: 0, alpha: 0.28).cgColor
    )
    let tilePath = CGPath(roundedRect: iconRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
    ctx.addPath(tilePath)
    ctx.setFillColor(NSColor(srgbRed: 0.078, green: 0.149, blue: 0.310, alpha: 1.0).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Clip to squircle tile
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()

    // Deep navy gradient backdrop (#1B3060 top -> #0F1D3E bottom)
    let bgColors = [
        NSColor(srgbRed: 0.125, green: 0.205, blue: 0.405, alpha: 1.0).cgColor,
        NSColor(srgbRed: 0.078, green: 0.149, blue: 0.310, alpha: 1.0).cgColor,
        NSColor(srgbRed: 0.055, green: 0.106, blue: 0.235, alpha: 1.0).cgColor
    ] as CFArray
    if let bgGradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bgColors, locations: [0.0, 0.55, 1.0]) {
        ctx.drawLinearGradient(
            bgGradient,
            start: CGPoint(x: s * 0.5, y: iconRect.maxY),
            end: CGPoint(x: s * 0.5, y: iconRect.minY),
            options: []
        )
    }

    // Subtle soft radial glow near top center
    let glowColors = [
        NSColor(srgbRed: 0.35, green: 0.55, blue: 0.90, alpha: 0.16).cgColor,
        NSColor(srgbRed: 0.10, green: 0.18, blue: 0.38, alpha: 0.0).cgColor
    ] as CFArray
    if let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: glowColors, locations: [0, 1]) {
        ctx.drawRadialGradient(
            glow,
            startCenter: CGPoint(x: s * 0.5, y: iconRect.maxY * 0.85),
            startRadius: 0,
            endCenter: CGPoint(x: s * 0.5, y: iconRect.maxY * 0.78),
            endRadius: iconRect.width * 0.65,
            options: [.drawsBeforeStartLocation]
        )
    }

    // Back rim of pocket opening (oval mouth behind the paper)
    let mouthCenterX = s * 0.5
    let mouthCenterY = s * 0.545
    let mouthW = iconRect.width * 0.66
    let mouthH = iconRect.height * 0.195
    let mouthRect = CGRect(x: mouthCenterX - mouthW / 2, y: mouthCenterY - mouthH / 2, width: mouthW, height: mouthH)

    // Outer lip behind paper
    let outerMouthPath = CGPath(ellipseIn: mouthRect.insetBy(dx: -s * 0.015, dy: -s * 0.012), transform: nil)
    ctx.saveGState()
    ctx.addPath(outerMouthPath)
    let lipColors = [
        NSColor(srgbRed: 0.62, green: 0.96, blue: 0.78, alpha: 1.0).cgColor,
        NSColor(srgbRed: 0.36, green: 0.82, blue: 0.59, alpha: 1.0).cgColor
    ] as CFArray
    ctx.clip()
    if let lipGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: lipColors, locations: [0, 1]) {
        ctx.drawLinearGradient(
            lipGrad,
            start: CGPoint(x: s * 0.5, y: mouthRect.maxY + s * 0.02),
            end: CGPoint(x: s * 0.5, y: mouthRect.minY),
            options: []
        )
    }
    ctx.restoreGState()

    // Inner dark green pocket cavity
    let innerMouthRect = mouthRect.insetBy(dx: s * 0.022, dy: s * 0.014)
    let innerMouthPath = CGPath(ellipseIn: innerMouthRect, transform: nil)
    ctx.saveGState()
    ctx.addPath(innerMouthPath)
    ctx.clip()
    let cavityColors = [
        NSColor(srgbRed: 0.14, green: 0.40, blue: 0.29, alpha: 1.0).cgColor,
        NSColor(srgbRed: 0.25, green: 0.60, blue: 0.44, alpha: 1.0).cgColor
    ] as CFArray
    if let cavityGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cavityColors, locations: [0, 1]) {
        ctx.drawLinearGradient(
            cavityGrad,
            start: CGPoint(x: s * 0.5, y: innerMouthRect.maxY),
            end: CGPoint(x: s * 0.5, y: innerMouthRect.minY),
            options: []
        )
    }
    ctx.restoreGState()

    // Crisp folded white document peeking out of the pocket
    ctx.saveGState()
    let paperW = iconRect.width * 0.515
    let paperH = iconRect.height * 0.44
    let paperX = s * 0.5 - paperW / 2
    let paperY = s * 0.42
    let foldSize = paperW * 0.27
    let pRadius = paperW * 0.095

    // Slight gentle tilt matching the cute handcrafted feel
    ctx.translateBy(x: s * 0.5, y: paperY + paperH * 0.5)
    ctx.rotate(by: 0.025)
    ctx.translateBy(x: -s * 0.5, y: -(paperY + paperH * 0.5))

    let paperPath = CGMutablePath()
    paperPath.move(to: CGPoint(x: paperX, y: paperY))
    paperPath.addLine(to: CGPoint(x: paperX, y: paperY + paperH - pRadius))
    paperPath.addQuadCurve(
        to: CGPoint(x: paperX + pRadius, y: paperY + paperH),
        control: CGPoint(x: paperX, y: paperY + paperH)
    )
    paperPath.addLine(to: CGPoint(x: paperX + paperW - foldSize, y: paperY + paperH))
    paperPath.addLine(to: CGPoint(x: paperX + paperW, y: paperY + paperH - foldSize))
    paperPath.addLine(to: CGPoint(x: paperX + paperW, y: paperY))
    paperPath.closeSubpath()

    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.010),
        blur: s * 0.028,
        color: NSColor(calibratedWhite: 0, alpha: 0.24).cgColor
    )
    ctx.addPath(paperPath)
    ctx.setFillColor(NSColor(srgbRed: 0.995, green: 0.992, blue: 0.978, alpha: 1.0).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Paper subtle surface shading
    ctx.saveGState()
    ctx.addPath(paperPath)
    ctx.clip()
    let paperColors = [
        NSColor(srgbRed: 1.0, green: 0.996, blue: 0.985, alpha: 1.0).cgColor,
        NSColor(srgbRed: 0.935, green: 0.942, blue: 0.938, alpha: 1.0).cgColor
    ] as CFArray
    if let paperGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: paperColors, locations: [0, 1]) {
        ctx.drawLinearGradient(
            paperGrad,
            start: CGPoint(x: paperX, y: paperY + paperH),
            end: CGPoint(x: paperX + paperW, y: paperY),
            options: []
        )
    }

    // Folded dog-ear corner flap
    let foldPath = CGMutablePath()
    let foldCornerX = paperX + paperW - foldSize
    let foldCornerY = paperY + paperH - foldSize
    let foldRadius = foldSize * 0.26
    foldPath.move(to: CGPoint(x: foldCornerX, y: paperY + paperH))
    foldPath.addLine(to: CGPoint(x: foldCornerX, y: foldCornerY + foldRadius))
    foldPath.addQuadCurve(
        to: CGPoint(x: foldCornerX + foldRadius, y: foldCornerY),
        control: CGPoint(x: foldCornerX, y: foldCornerY)
    )
    foldPath.addLine(to: CGPoint(x: paperX + paperW, y: foldCornerY))
    foldPath.closeSubpath()

    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: -s * 0.004, height: -s * 0.008),
        blur: s * 0.015,
        color: NSColor(calibratedWhite: 0, alpha: 0.16).cgColor
    )
    ctx.addPath(foldPath)
    ctx.setFillColor(NSColor(srgbRed: 0.96, green: 0.96, blue: 0.955, alpha: 1.0).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.restoreGState() // end paper clip
    ctx.restoreGState() // end paper rotation

    // Front Mint Pouch Body (plump rounded silhouette seamlessly joined with outer rim)
    let bodyTopY = mouthCenterY
    let bodyBottomY = iconRect.minY + iconRect.height * 0.115
    let bodyLeftRimX = mouthCenterX - mouthW * 0.5 - s * 0.015
    let bodyRightRimX = mouthCenterX + mouthW * 0.5 + s * 0.015
    let bellyLeftX = iconRect.minX + iconRect.width * 0.105
    let bellyRightX = iconRect.maxX - iconRect.width * 0.105
    let dipY = bodyTopY - iconRect.height * 0.102

    let pouchPath = CGMutablePath()
    pouchPath.move(to: CGPoint(x: bodyLeftRimX, y: bodyTopY))
    // Gently scooped front lip
    pouchPath.addCurve(
        to: CGPoint(x: bodyRightRimX, y: bodyTopY),
        control1: CGPoint(x: s * 0.34, y: dipY),
        control2: CGPoint(x: s * 0.66, y: dipY)
    )
    // Right plump cheek down to soft rounded bottom
    pouchPath.addCurve(
        to: CGPoint(x: bellyRightX, y: bodyBottomY + iconRect.height * 0.175),
        control1: CGPoint(x: bodyRightRimX + iconRect.width * 0.045, y: bodyTopY - iconRect.height * 0.10),
        control2: CGPoint(x: bellyRightX + iconRect.width * 0.018, y: bodyBottomY + iconRect.height * 0.31)
    )
    pouchPath.addCurve(
        to: CGPoint(x: s * 0.5, y: bodyBottomY),
        control1: CGPoint(x: bellyRightX - iconRect.width * 0.015, y: bodyBottomY + iconRect.height * 0.025),
        control2: CGPoint(x: s * 0.67, y: bodyBottomY)
    )
    // Soft rounded bottom up to left plump cheek
    pouchPath.addCurve(
        to: CGPoint(x: bellyLeftX, y: bodyBottomY + iconRect.height * 0.175),
        control1: CGPoint(x: s * 0.33, y: bodyBottomY),
        control2: CGPoint(x: bellyLeftX + iconRect.width * 0.015, y: bodyBottomY + iconRect.height * 0.025)
    )
    pouchPath.addCurve(
        to: CGPoint(x: bodyLeftRimX, y: bodyTopY),
        control1: CGPoint(x: bellyLeftX - iconRect.width * 0.018, y: bodyBottomY + iconRect.height * 0.31),
        control2: CGPoint(x: bodyLeftRimX - iconRect.width * 0.045, y: bodyTopY - iconRect.height * 0.10)
    )
    pouchPath.closeSubpath()

    // Soft ambient shadow under pouch
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.022),
        blur: s * 0.045,
        color: NSColor(calibratedWhite: 0, alpha: 0.42).cgColor
    )
    ctx.addPath(pouchPath)
    ctx.setFillColor(NSColor(srgbRed: 0.388, green: 0.902, blue: 0.682, alpha: 1.0).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // 3D Plush Mint Shading on Pouch
    ctx.saveGState()
    ctx.addPath(pouchPath)
    ctx.clip()

    let bodyColors = [
        NSColor(srgbRed: 0.665, green: 0.975, blue: 0.815, alpha: 1.0).cgColor,
        NSColor(srgbRed: 0.475, green: 0.925, blue: 0.710, alpha: 1.0).cgColor,
        NSColor(srgbRed: 0.295, green: 0.785, blue: 0.560, alpha: 1.0).cgColor
    ] as CFArray
    if let bodyGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bodyColors, locations: [0.0, 0.52, 1.0]) {
        ctx.drawLinearGradient(
            bodyGrad,
            start: CGPoint(x: s * 0.5, y: bodyTopY),
            end: CGPoint(x: s * 0.5, y: bodyBottomY),
            options: []
        )
    }

    // Soft pillowy radial highlight on center-upper belly
    let highlightColors = [
        NSColor(srgbRed: 0.85, green: 1.0, blue: 0.92, alpha: 0.36).cgColor,
        NSColor(srgbRed: 0.50, green: 0.92, blue: 0.72, alpha: 0.0).cgColor
    ] as CFArray
    if let hlGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: highlightColors, locations: [0, 1]) {
        ctx.drawRadialGradient(
            hlGrad,
            startCenter: CGPoint(x: s * 0.5, y: bodyTopY - iconRect.height * 0.16),
            startRadius: 0,
            endCenter: CGPoint(x: s * 0.5, y: bodyTopY - iconRect.height * 0.18),
            endRadius: iconRect.width * 0.44,
            options: [.drawsBeforeStartLocation]
        )
    }

    // Bright rim highlight along the scooped front lip
    let frontRim = CGMutablePath()
    frontRim.move(to: CGPoint(x: bodyLeftRimX, y: bodyTopY))
    frontRim.addCurve(
        to: CGPoint(x: bodyRightRimX, y: bodyTopY),
        control1: CGPoint(x: s * 0.34, y: dipY),
        control2: CGPoint(x: s * 0.66, y: dipY)
    )
    ctx.addPath(frontRim)
    ctx.setStrokeColor(NSColor(srgbRed: 0.82, green: 1.0, blue: 0.91, alpha: 0.80).cgColor)
    ctx.setLineWidth(s * 0.014)
    ctx.setLineCap(.round)
    ctx.strokePath()

    ctx.restoreGState() // end pouch clip

    // Two expressive dark oval eyes (#142B36)
    let eyeW = iconRect.width * 0.068
    let eyeH = iconRect.height * 0.098
    let eyeOffsetX = iconRect.width * 0.125
    let eyeY = bodyBottomY + (bodyTopY - bodyBottomY) * 0.435

    let leftEye = CGRect(x: s * 0.5 - eyeOffsetX - eyeW / 2, y: eyeY - eyeH / 2, width: eyeW, height: eyeH)
    let rightEye = CGRect(x: s * 0.5 + eyeOffsetX - eyeW / 2, y: eyeY - eyeH / 2, width: eyeW, height: eyeH)

    ctx.setFillColor(NSColor(srgbRed: 0.090, green: 0.165, blue: 0.225, alpha: 1.0).cgColor)
    ctx.fillEllipse(in: leftEye)
    ctx.fillEllipse(in: rightEye)

    // Subtle crisp inner border on squircle
    ctx.addPath(tilePath)
    ctx.setStrokeColor(NSColor(calibratedWhite: 1.0, alpha: 0.10).cgColor)
    ctx.setLineWidth(s * 0.004)
    ctx.strokePath()

    ctx.restoreGState() // end tile clip
    guard let cgImage = ctx.makeImage() else {
        fatalError("Failed to create CGImage")
    }
    return cgImage
}

func pngData(_ cgImage: CGImage, pixelSize: Int) throws -> Data {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
    guard let ctx = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: bitmapInfo
    ) else {
        throw NSError(domain: "IconGen", code: 1)
    }
    ctx.interpolationQuality = .high
    ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: pixelSize, height: pixelSize))
    guard let scaled = ctx.makeImage() else {
        throw NSError(domain: "IconGen", code: 2)
    }
    let rep = NSBitmapImageRep(cgImage: scaled)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "IconGen", code: 3)
    }
    return data
}

func appendUInt32BE(_ value: UInt32, to data: inout Data) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

let master = renderPocketBuddyImage(pixelSize: 1024)

// Export 512px preview PNG
try pngData(master, pixelSize: 512).write(to: outputURL.appendingPathComponent("AppIconPreview.png"))

// Write standard Apple ICNS container directly (PNG chunks for all Retina & 1x sizes)
let icnsChunks: [(String, Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("icp6", 64),
    ("ic07", 128),
    ("ic08", 256),
    ("ic09", 512),
    ("ic10", 1024),
    ("ic11", 32),
    ("ic12", 64),
    ("ic13", 256),
    ("ic14", 512)
]

var bodyData = Data()
for (fourCC, px) in icnsChunks {
    let png = try pngData(master, pixelSize: px)
    bodyData.append(contentsOf: fourCC.utf8)
    appendUInt32BE(UInt32(8 + png.count), to: &bodyData)
    bodyData.append(png)
}

var icnsData = Data()
icnsData.append(contentsOf: "icns".utf8)
appendUInt32BE(UInt32(8 + bodyData.count), to: &icnsData)
icnsData.append(bodyData)

let icnsURL = outputURL.appendingPathComponent("AppIcon.icns")
try icnsData.write(to: icnsURL, options: .atomic)
print("Generated \(icnsURL.path) (\(icnsData.count) bytes)")
