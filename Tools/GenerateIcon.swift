import AppKit

// Builds a 1024×1024 macOS app icon from a square source image.
// Usage: swift Tools/GenerateIcon.swift <source> [output]

let arguments = CommandLine.arguments
let sourcePath = arguments.count > 1 ? arguments[1] : "Resources/AppIconSource.jpg"
let outputPath = arguments.count > 2 ? arguments[2] : "build/icon-1024.png"
let side: CGFloat = 1024

guard let source = NSImage(contentsOfFile: sourcePath) else {
    FileHandle.standardError.write(Data("Gagal membuka gambar: \(sourcePath)\n".utf8))
    exit(1)
}

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(side),
    pixelsHigh: Int(side),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    FileHandle.standardError.write(Data("Gagal membuat bitmap\n".utf8))
    exit(1)
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSGraphicsContext.current?.imageInterpolation = .high

NSColor.clear.setFill()
NSRect(x: 0, y: 0, width: side, height: side).fill()

// macOS-style rounded square (roughly the Big Sur icon grid).
let body = NSRect(x: 0, y: 0, width: side, height: side)
let radius = side * 0.2237
let shape = NSBezierPath(roundedRect: body, xRadius: radius, yRadius: radius)

NSGraphicsContext.saveGraphicsState()
shape.addClip()
source.draw(in: body, from: .zero, operation: .sourceOver, fraction: 1)
NSGraphicsContext.restoreGraphicsState()

// Subtle inner highlight so the icon reads well on light and dark backgrounds.
let border = NSBezierPath(roundedRect: body.insetBy(dx: 3, dy: 3), xRadius: radius - 3, yRadius: radius - 3)
NSColor.white.withAlphaComponent(0.10).setStroke()
border.lineWidth = 6
border.stroke()

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write(Data("Gagal encode PNG\n".utf8))
    exit(1)
}

let url = URL(fileURLWithPath: outputPath)
try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
do {
    try png.write(to: url)
    print(url.path)
} catch {
    FileHandle.standardError.write(Data("Gagal menulis ikon: \(error)\n".utf8))
    exit(1)
}
