import AppKit

// Draws the app icon, headphones around a sound wave, at every size macOS asks for.
// Usage: swift App/icon.swift <folder>.iconset

func draw(_ pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let scale = NSAffineTransform()
    scale.scale(by: CGFloat(pixels) / 1024)
    scale.concat()

    // Apple's icon grid: an 824-point rounded square centred in a 1024-point canvas.
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(starting: NSColor(srgbRed: 0.27, green: 0.60, blue: 1.00, alpha: 1),
               ending: NSColor(srgbRed: 0.25, green: 0.27, blue: 0.82, alpha: 1))!.draw(in: tile, angle: -90)

    NSColor.white.set()
    let band = NSBezierPath()
    band.appendArc(withCenter: NSPoint(x: 512, y: 500), radius: 236, startAngle: 0, endAngle: 180)
    band.lineWidth = 58
    band.stroke()
    for x in [226.0, 688.0] {  // ear cups
        NSBezierPath(roundedRect: NSRect(x: x, y: 306, width: 110, height: 216), xRadius: 52, yRadius: 52).fill()
    }
    for (i, height) in [84.0, 168, 252, 168, 84].enumerated() {  // sound wave
        NSBezierPath(roundedRect: NSRect(x: 512 - 20 + Double(i - 2) * 62, y: 430 - height / 2, width: 40, height: height),
                     xRadius: 20, yRadius: 20).fill()
    }
    return bitmap.representation(using: .png, properties: [:])!
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: folder.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: folder.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
