#!/usr/bin/env swift
// Draws the app icon into the asset catalog: a note in front of a stack.
// Usage: swift scripts/make-icon.swift [output.appiconset]

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let output = URL(filePath: CommandLine.arguments.dropFirst().first
    ?? "Snotes/Assets.xcassets/AppIcon.appiconset", directoryHint: .isDirectory)
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [
        CGFloat(hex >> 16 & 0xFF) / 255,
        CGFloat(hex >> 8 & 0xFF) / 255,
        CGFloat(hex & 0xFF) / 255,
        alpha,
    ])!
}

func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

/// Draws on a 1024-point canvas with the origin at the top left.
func draw(in context: CGContext, pixels: CGFloat) {
    let scale = pixels / 1024
    context.translateBy(x: 0, y: pixels)
    context.scaleBy(x: scale, y: -scale)

    // Shadow offsets and blurs are in pixels, unaffected by the transform.
    func shadow(offset: CGFloat, blur: CGFloat, alpha: CGFloat) {
        context.setShadow(
            offset: CGSize(width: 0, height: -offset * scale),
            blur: blur * scale,
            color: color(0x000000, alpha)
        )
    }

    // The standard macOS icon shape: 824 points square with a margin.
    let tile = rounded(CGRect(x: 100, y: 100, width: 824, height: 824), 186)
    context.saveGState()
    shadow(offset: 10, blur: 24, alpha: 0.3)
    context.addPath(tile)
    context.setFillColor(color(0x1F6F78))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(tile)
    context.clip()
    let gradient = CGGradient(
        colorsSpace: space,
        colors: [color(0x37A6A0), color(0x17475F)] as CFArray,
        locations: [0, 1]
    )!
    context.drawLinearGradient(
        gradient,
        start: CGPoint(x: 512, y: 100),
        end: CGPoint(x: 512, y: 924),
        options: []
    )
    context.restoreGState()

    // The sheet behind, tilted.
    context.saveGState()
    context.translateBy(x: 512, y: 512)
    context.rotate(by: -0.13)
    shadow(offset: 8, blur: 20, alpha: 0.25)
    context.addPath(rounded(CGRect(x: -245, y: -300, width: 490, height: 600), 36))
    context.setFillColor(color(0xF2C14E))
    context.fillPath()
    context.restoreGState()

    // The front sheet, with its top right corner folded down.
    let sheet = CGRect(x: 272, y: 222, width: 500, height: 610)
    let fold: CGFloat = 120, radius: CGFloat = 36
    let paper = CGMutablePath()
    paper.move(to: CGPoint(x: sheet.minX + radius, y: sheet.minY))
    paper.addLine(to: CGPoint(x: sheet.maxX - fold, y: sheet.minY))
    paper.addLine(to: CGPoint(x: sheet.maxX, y: sheet.minY + fold))
    paper.addArc(tangent1End: CGPoint(x: sheet.maxX, y: sheet.maxY),
                 tangent2End: CGPoint(x: sheet.minX, y: sheet.maxY), radius: radius)
    paper.addArc(tangent1End: CGPoint(x: sheet.minX, y: sheet.maxY),
                 tangent2End: CGPoint(x: sheet.minX, y: sheet.minY), radius: radius)
    paper.addArc(tangent1End: CGPoint(x: sheet.minX, y: sheet.minY),
                 tangent2End: CGPoint(x: sheet.maxX, y: sheet.minY), radius: radius)
    paper.closeSubpath()

    context.saveGState()
    shadow(offset: 16, blur: 36, alpha: 0.35)
    context.addPath(paper)
    context.setFillColor(color(0xFFFCF4))
    context.fillPath()
    context.restoreGState()

    context.move(to: CGPoint(x: sheet.maxX - fold, y: sheet.minY))
    context.addLine(to: CGPoint(x: sheet.maxX - fold, y: sheet.minY + fold - 24))
    context.addQuadCurve(to: CGPoint(x: sheet.maxX - fold + 24, y: sheet.minY + fold),
                         control: CGPoint(x: sheet.maxX - fold, y: sheet.minY + fold))
    context.addLine(to: CGPoint(x: sheet.maxX, y: sheet.minY + fold))
    context.closePath()
    context.setFillColor(color(0xE3D9C2))
    context.fillPath()

    // Lines of text, indented like a snippet.
    let lines: [(x: CGFloat, y: CGFloat, width: CGFloat, hex: UInt32)] = [
        (336, 318, 230, 0xE8743B),
        (336, 422, 360, 0x5B6770),
        (396, 506, 250, 0x2F9C95),
        (396, 590, 310, 0x7A5EA8),
        (336, 674, 190, 0x5B6770),
    ]
    for line in lines {
        context.addPath(rounded(CGRect(x: line.x, y: line.y, width: line.width, height: 44), 22))
        context.setFillColor(color(line.hex))
        context.fillPath()
    }
}

func write(pixels: Int, to url: URL) throws {
    let context = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    draw(in: context, pixels: CGFloat(pixels))
    guard let destination = CGImageDestinationCreateWithURL(
        url as CFURL, UTType.png.identifier as CFString, 1, nil
    ) else { throw CocoaError(.fileWriteUnknown) }
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
}

try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
var images: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let name = "icon_\(points)x\(points)\(factor == 2 ? "@2x" : "").png"
        try write(pixels: points * factor, to: output.appending(path: name))
        images.append([
            "idiom": "mac", "size": "\(points)x\(points)",
            "scale": "\(factor)x", "filename": name,
        ])
    }
}
let info: [String: Any] = ["author": "xcode", "version": 1]
for (url, contents) in [
    (output, ["images": images, "info": info] as [String: Any]),
    (output.deletingLastPathComponent(), ["info": info]),
] {
    try JSONSerialization
        .data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
        .write(to: url.appending(path: "Contents.json"))
}
print("Wrote \(images.count) images to \(output.path(percentEncoded: false))")
