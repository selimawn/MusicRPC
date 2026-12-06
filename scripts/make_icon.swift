import AppKit

let size = 1024
let output = URL(fileURLWithPath: "Resources")
try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

guard let bitmap = NSBitmapImageRep(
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
) else {
    fatalError("bitmap")
}
guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
    fatalError("context")
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context

let rect = NSRect(x: 0, y: 0, width: CGFloat(size), height: CGFloat(size))
NSColor.clear.setFill()
rect.fill()

let inset: CGFloat = 48
let rounded = NSBezierPath(
    roundedRect: rect.insetBy(dx: inset, dy: inset),
    xRadius: 220,
    yRadius: 220
)
let gradient = NSGradient(colors: [
    NSColor(calibratedRed: 0.91, green: 0.16, blue: 0.22, alpha: 1),
    NSColor(calibratedRed: 0.98, green: 0.48, blue: 0.12, alpha: 1),
])
gradient?.draw(in: rounded, angle: -45)

if let symbol = NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)?
    .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 520, weight: .semibold)) {
    let tinted = NSImage(size: symbol.size, flipped: false) { symbolRect in
        symbol.draw(in: symbolRect)
        NSColor.white.set()
        symbolRect.fill(using: .sourceAtop)
        return true
    }
    let maxSide = CGFloat(size) * 0.52
    let scale = min(maxSide / tinted.size.width, maxSide / tinted.size.height)
    let drawSize = NSSize(width: tinted.size.width * scale, height: tinted.size.height * scale)
    let drawRect = NSRect(
        x: (CGFloat(size) - drawSize.width) / 2,
        y: (CGFloat(size) - drawSize.height) / 2 - 8,
        width: drawSize.width,
        height: drawSize.height
    )
    tinted.draw(in: drawRect)
}

context.flushGraphics()
NSGraphicsContext.restoreGraphicsState()

guard let png = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("png")
}
try png.write(to: output.appendingPathComponent("AppIcon-1024.png"))
print("wrote Resources/AppIcon-1024.png")