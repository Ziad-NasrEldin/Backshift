// Draws the app icon and the DMG background: swift scripts/make-icon.swift
import AppKit

let red = CGColor(srgbRed: 0xE8 / 255, green: 0x32 / 255, blue: 0x1F / 255, alpha: 1)
let blue = CGColor(srgbRed: 0x1F / 255, green: 0x3D / 255, blue: 0xF5 / 255, alpha: 1)
let overlap = CGColor(srgbRed: 0x17 / 255, green: 0x0B / 255, blue: 0x52 / 255, alpha: 1)

func gray(_ w: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: w, green: w * 1.002, blue: min(1, w * 1.02), alpha: a) }

func arrow(_ r: CGRect) -> CGPath {
    // Same outline as ShiftArrow in Brand.swift, y up, with softened corners.
    let points: [(CGFloat, CGFloat)] = [(5, 0), (10, 5.4), (7.3, 5.4), (7.3, 10), (2.7, 10), (2.7, 5.4), (0, 5.4)]
    let p = points.map { CGPoint(x: r.minX + $0.0 / 10 * r.width, y: r.maxY - $0.1 / 10 * r.height) }
    let path = CGMutablePath(), radius = r.width * 0.028
    path.move(to: CGPoint(x: (p[6].x + p[0].x) / 2, y: (p[6].y + p[0].y) / 2))
    for i in 0..<7 { path.addArc(tangent1End: p[i], tangent2End: p[(i + 1) % 7], radius: radius) }
    path.closeSubpath()
    return path
}

func overprint(_ c: CGContext, center: CGPoint, size: CGFloat, slip: CGFloat) {
    let a = arrow(CGRect(x: center.x - size / 2 - slip, y: center.y - size / 2 - slip, width: size, height: size))
    let b = arrow(CGRect(x: center.x - size / 2 + slip, y: center.y - size / 2 + slip, width: size, height: size))
    c.addPath(a); c.setFillColor(red); c.fillPath()
    c.addPath(b); c.setFillColor(blue); c.fillPath()
    c.saveGState(); c.addPath(a); c.clip(); c.addPath(b); c.setFillColor(overlap); c.fillPath(); c.restoreGState()
}

func image(_ w: Int, _ h: Int, _ draw: (CGContext) -> Void) -> Data {
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.interpolationQuality = .high
    draw(c)
    return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
}

func gradient(_ c: CGContext, _ colors: [CGColor], from: CGPoint, to: CGPoint) {
    let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: nil)!
    c.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

/// A keycap seen from the front: skirt, then a slightly dished top.
func icon(_ px: Int) -> Data {
    image(px, px) { c in
        let s = CGFloat(px) / 1024
        c.scaleBy(x: s, y: s)
        let body = CGRect(x: 100, y: 100, width: 824, height: 824)
        let skirt = CGPath(roundedRect: body, cornerWidth: 186, cornerHeight: 186, transform: nil)
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -12 * s), blur: 28 * s, color: gray(0, 0.32))
        c.addPath(skirt); c.setFillColor(gray(0.8)); c.fillPath()
        c.restoreGState()
        c.saveGState()
        c.addPath(skirt); c.clip()
        gradient(c, [gray(0.93), gray(0.74)], from: CGPoint(x: 512, y: 924), to: CGPoint(x: 512, y: 100))
        c.restoreGState()

        let top = CGPath(roundedRect: CGRect(x: 134, y: 172, width: 756, height: 732), cornerWidth: 160, cornerHeight: 160, transform: nil)
        c.saveGState()
        c.addPath(top); c.clip()
        gradient(c, [gray(0.955), gray(1)], from: CGPoint(x: 512, y: 904), to: CGPoint(x: 512, y: 172))
        c.restoreGState()
        c.addPath(top); c.setStrokeColor(gray(1, 0.9)); c.setLineWidth(3); c.strokePath()

        overprint(c, center: CGPoint(x: 512, y: 538), size: 440, slip: 50)
    }
}

let root = URL(filePath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let resources = root.appending(path: "Resources")
let set = FileManager.default.temporaryDirectory.appending(path: "AppIcon.iconset")
try? FileManager.default.removeItem(at: set)
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try icon(size).write(to: set.appending(path: "icon_\(size)x\(size).png"))
    try icon(size * 2).write(to: set.appending(path: "icon_\(size)x\(size)@2x.png"))
}
let make = Process()
make.executableURL = URL(filePath: "/usr/bin/iconutil")
make.arguments = ["-c", "icns", set.path, "-o", resources.appending(path: "AppIcon.icns").path]
try make.run(); make.waitUntilExit()
try icon(1024).write(to: resources.appending(path: "icon.png"))

// DMG window: 660 by 420 points. Icons sit at (170, 215) and (490, 215) from the top left.
for scale in [1, 2] {
    let data = image(660 * scale, 420 * scale) { c in
        c.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        c.setFillColor(gray(0.955)); c.fill(CGRect(x: 0, y: 0, width: 660, height: 420))
        // The arrow lies on its side and points at Applications.
        func side(_ x: CGFloat, _ y: CGFloat) -> CGPath {
            var t = CGAffineTransform(translationX: x, y: y).rotated(by: -.pi / 2)
            return arrow(CGRect(x: -38, y: -38, width: 76, height: 76)).copy(using: &t)!
        }
        let a = side(324, 199), b = side(336, 211)
        c.addPath(a); c.setFillColor(red); c.fillPath()
        c.addPath(b); c.setFillColor(blue); c.fillPath()
        c.saveGState(); c.addPath(a); c.clip(); c.addPath(b); c.setFillColor(overlap); c.fillPath(); c.restoreGState()
        let style = NSMutableParagraphStyle(); style.alignment = .center
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        ("Drag Backshift into Applications" as NSString).draw(
            in: CGRect(x: 0, y: 336, width: 660, height: 34),
            withAttributes: [.font: NSFont.systemFont(ofSize: 21, weight: .bold), .foregroundColor: NSColor(white: 0.1, alpha: 1), .paragraphStyle: style])
    }
    try data.write(to: resources.appending(path: scale == 1 ? "dmg.png" : "dmg@2x.png"))
}
print("Wrote \(resources.path)")
