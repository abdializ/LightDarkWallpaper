import AppKit
import Foundation

func drawIcon(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    guard let ctx = NSGraphicsContext.current?.cgContext else {
        image.unlockFocus()
        return image
    }

    // macOS icon inset (~10% padding) and rounded rect
    let inset = size * 0.08
    let iconRect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let cornerRadius = iconRect.width * 0.225
    let clipPath = CGPath(roundedRect: iconRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Subtle drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.015), blur: size * 0.03, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.addPath(clipPath)
    ctx.setFillColor(NSColor.black.cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Clip to rounded square
    ctx.saveGState()
    ctx.addPath(clipPath)
    ctx.clip()

    let colorSpace = CGColorSpaceCreateDeviceRGB()

    // Left half: Light Mode sky gradient
    let leftRect = CGRect(x: iconRect.minX, y: iconRect.minY, width: iconRect.width / 2, height: iconRect.height)
    ctx.saveGState()
    ctx.clip(to: leftRect)
    let lightColors = [
        NSColor(calibratedRed: 0.99, green: 0.88, blue: 0.65, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.45, green: 0.76, blue: 0.98, alpha: 1.0).cgColor
    ] as CFArray
    if let lightGrad = CGGradient(colorsSpace: colorSpace, colors: lightColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            lightGrad,
            start: CGPoint(x: leftRect.midX, y: leftRect.minY),
            end: CGPoint(x: leftRect.midX, y: leftRect.maxY),
            options: []
        )
    }
    ctx.restoreGState()

    // Right half: Dark Mode night gradient
    let rightRect = CGRect(x: iconRect.midX, y: iconRect.minY, width: iconRect.width / 2, height: iconRect.height)
    ctx.saveGState()
    ctx.clip(to: rightRect)
    let darkColors = [
        NSColor(calibratedRed: 0.14, green: 0.15, blue: 0.28, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.06, green: 0.07, blue: 0.14, alpha: 1.0).cgColor
    ] as CFArray
    if let darkGrad = CGGradient(colorsSpace: colorSpace, colors: darkColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            darkGrad,
            start: CGPoint(x: rightRect.midX, y: rightRect.minY),
            end: CGPoint(x: rightRect.midX, y: rightRect.maxY),
            options: []
        )
    }
    ctx.restoreGState()

    // Center split circle emblem
    let center = CGPoint(x: iconRect.midX, y: iconRect.midY)
    let radius = iconRect.width * 0.27

    // Left semicircle (warm sun)
    ctx.saveGState()
    ctx.clip(to: leftRect)
    ctx.setFillColor(NSColor(calibratedRed: 1.0, green: 0.96, blue: 0.85, alpha: 0.95).cgColor)
    ctx.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    ctx.restoreGState()

    // Right semicircle (crescent moon cutout)
    ctx.saveGState()
    ctx.clip(to: rightRect)
    ctx.setFillColor(NSColor(calibratedRed: 0.85, green: 0.90, blue: 1.0, alpha: 0.92).cgColor)
    ctx.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))

    // Subtle stars on dark side
    let stars: [(CGFloat, CGFloat, CGFloat)] = [
        (0.76, 0.78, 0.018),
        (0.84, 0.64, 0.012),
        (0.72, 0.26, 0.015)
    ]
    ctx.setFillColor(NSColor.white.withAlphaComponent(0.85).cgColor)
    for (sx, sy, sr) in stars {
        let px = iconRect.minX + iconRect.width * sx
        let py = iconRect.minY + iconRect.height * sy
        let r = iconRect.width * sr
        ctx.fillEllipse(in: CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2))
    }
    ctx.restoreGState()

    // Crisp center divider line
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.25).cgColor)
    ctx.setLineWidth(max(1, size * 0.004))
    ctx.move(to: CGPoint(x: iconRect.midX, y: iconRect.minY))
    ctx.addLine(to: CGPoint(x: iconRect.midX, y: iconRect.maxY))
    ctx.strokePath()

    ctx.restoreGState()
    image.unlockFocus()
    return image
}

func savePNG(_ image: NSImage, to url: URL, pixelSize: Int) throws {
    guard let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff) else {
        throw NSError(domain: "IconGen", code: 1)
    }
    rep.size = NSSize(width: pixelSize, height: pixelSize)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "IconGen", code: 2)
    }
    try png.write(to: url)
}

let iconsetURL = URL(fileURLWithPath: "AppIcon.iconset")
try? FileManager.default.removeItem(at: iconsetURL)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

let specs: [(String, Int)] = [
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

for (name, px) in specs {
    let img = drawIcon(size: CGFloat(px))
    try savePNG(img, to: iconsetURL.appendingPathComponent(name), pixelSize: px)
}
print("Generated AppIcon.iconset")
