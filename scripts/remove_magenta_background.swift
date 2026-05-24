import AppKit
import Foundation

guard CommandLine.arguments.count == 3 else {
    fputs("Usage: remove_magenta_background.swift <input> <output>\n", stderr)
    exit(2)
}

let inputURL = URL(fileURLWithPath: CommandLine.arguments[1])
let outputURL = URL(fileURLWithPath: CommandLine.arguments[2])

guard let source = NSImage(contentsOf: inputURL),
      let cgImage = source.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fputs("Unable to open input image\n", stderr)
    exit(1)
}

let width = cgImage.width
let height = cgImage.height
let bytesPerRow = width * 4
var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)

let colorSpace = CGColorSpaceCreateDeviceRGB()
let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue

guard let context = CGContext(
    data: &pixels,
    width: width,
    height: height,
    bitsPerComponent: 8,
    bytesPerRow: bytesPerRow,
    space: colorSpace,
    bitmapInfo: bitmapInfo
) else {
    fputs("Unable to create bitmap context\n", stderr)
    exit(1)
}

context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

func clamp(_ value: Double, _ lower: Double, _ upper: Double) -> Double {
    min(max(value, lower), upper)
}

for index in stride(from: 0, to: pixels.count, by: 4) {
    let red = Double(pixels[index])
    let green = Double(pixels[index + 1])
    let blue = Double(pixels[index + 2])

    let magentaDelta = min(red - green, blue - green)
    let magentaDominance = (red + blue) - (green * 2)
    let isLikelyMagenta =
        (red > 110 && blue > 120 && green < 180 && magentaDelta > 24) ||
        (red > 55 && blue > 70 && green < 80 && magentaDominance > 90)

    guard isLikelyMagenta else { continue }

    let alphaScale = clamp((80 - max(magentaDelta, magentaDominance / 2)) / 42, 0, 1)
    let alpha = UInt8((alphaScale * 255).rounded())

    if alpha == 0 {
        pixels[index] = 0
        pixels[index + 1] = 0
        pixels[index + 2] = 0
        pixels[index + 3] = 0
    } else {
        // Light despill for antialiased edge pixels.
        pixels[index] = UInt8((red * alphaScale).rounded())
        pixels[index + 1] = UInt8(green.rounded())
        pixels[index + 2] = UInt8((blue * alphaScale).rounded())
        pixels[index + 3] = alpha
    }
}

guard let outputContext = CGContext(
    data: &pixels,
    width: width,
    height: height,
    bitsPerComponent: 8,
    bytesPerRow: bytesPerRow,
    space: colorSpace,
    bitmapInfo: bitmapInfo
), let outputImage = outputContext.makeImage() else {
    fputs("Unable to create output image\n", stderr)
    exit(1)
}

let bitmap = NSBitmapImageRep(cgImage: outputImage)
guard let pngData = bitmap.representation(using: .png, properties: [:]) else {
    fputs("Unable to encode output PNG\n", stderr)
    exit(1)
}

try pngData.write(to: outputURL)
