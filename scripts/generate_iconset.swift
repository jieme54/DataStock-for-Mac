import AppKit
import Foundation

guard CommandLine.arguments.count == 3 else {
    fputs("Usage: generate_iconset.swift <source-png> <iconset-dir>\n", stderr)
    exit(2)
}

let sourceURL = URL(fileURLWithPath: CommandLine.arguments[1])
let iconsetURL = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)

guard let image = NSImage(contentsOf: sourceURL) else {
    fputs("Unable to open source image\n", stderr)
    exit(1)
}

try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

let outputs: [(name: String, size: Int)] = [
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

for output in outputs {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: output.size,
        pixelsHigh: output.size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bitmapFormat: .alphaFirst,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        fputs("Unable to create bitmap for \(output.name)\n", stderr)
        exit(1)
    }

    rep.size = NSSize(width: output.size, height: output.size)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor.clear.setFill()
    NSRect(x: 0, y: 0, width: output.size, height: output.size).fill()
    image.draw(
        in: NSRect(x: 0, y: 0, width: output.size, height: output.size),
        from: .zero,
        operation: .sourceOver,
        fraction: 1
    )
    NSGraphicsContext.restoreGraphicsState()

    guard let data = rep.representation(using: .png, properties: [:]) else {
        fputs("Unable to encode \(output.name)\n", stderr)
        exit(1)
    }
    try data.write(to: iconsetURL.appendingPathComponent(output.name))
}
