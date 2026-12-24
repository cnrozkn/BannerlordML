// Draws the app icon: a war banner on a spear. Run: swift scripts/make-icon.swift Resources/AppIcon.icns
import AppKit

func color(_ hex: Int, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a) }
func gradient(_ c: CGContext, _ stops: [(Int, CGFloat)], from: CGPoint, to: CGPoint) {
    let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: stops.map { color($0.0) } as CFArray, locations: stops.map(\.1))!
    c.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

/// Everything is laid out on a 1024-point square, y up.
func draw(_ c: CGContext) {
    // Tile
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -12), blur: 26, color: color(0, 0.34)); c.addPath(tile); c.setFillColor(color(0x2A1512)); c.fillPath(); c.restoreGState()
    c.saveGState(); c.addPath(tile); c.clip()
    gradient(c, [(0x5E241C, 0), (0x331410, 0.55), (0x1D0C0A, 1)], from: CGPoint(x: 512, y: 924), to: CGPoint(x: 512, y: 100))
    // Hills, for a horizon behind the banner
    let hills = CGMutablePath(); hills.move(to: CGPoint(x: 100, y: 292)); hills.addCurve(to: CGPoint(x: 540, y: 268), control1: CGPoint(x: 250, y: 372), control2: CGPoint(x: 380, y: 306))
    hills.addCurve(to: CGPoint(x: 924, y: 318), control1: CGPoint(x: 680, y: 236), control2: CGPoint(x: 800, y: 352)); hills.addLine(to: CGPoint(x: 924, y: 100)); hills.addLine(to: CGPoint(x: 100, y: 100)); hills.closeSubpath()
    c.addPath(hills); c.setFillColor(color(0x140807, 0.75)); c.fillPath(); c.restoreGState()

    // Spear shaft and head
    let x: CGFloat = 512
    func metal(_ p: CGPath, _ r: CGRect) { c.saveGState(); c.addPath(p); c.clip(); gradient(c, [(0x9C6B2E, 0), (0xF0CF8A, 0.45), (0x8A5A24, 1)], from: CGPoint(x: r.minX, y: 0), to: CGPoint(x: r.maxX, y: 0)); c.restoreGState() }
    let shaft = CGRect(x: x - 11, y: 176, width: 22, height: 610); metal(CGPath(roundedRect: shaft, cornerWidth: 11, cornerHeight: 11, transform: nil), shaft)
    let head = CGMutablePath(); head.move(to: CGPoint(x: x, y: 882)); head.addQuadCurve(to: CGPoint(x: x + 36, y: 794), control: CGPoint(x: x + 34, y: 842)); head.addLine(to: CGPoint(x: x, y: 764)); head.addLine(to: CGPoint(x: x - 36, y: 794)); head.addQuadCurve(to: CGPoint(x: x, y: 882), control: CGPoint(x: x - 34, y: 842)); head.closeSubpath()
    metal(head, CGRect(x: x - 36, y: 764, width: 72, height: 118))

    // Cloth: hangs from the crossbar and ends in two tails
    let l: CGFloat = 316, r: CGFloat = 708, top: CGFloat = 726, tails: CGFloat = 268, notch: CGFloat = 372
    let cloth = CGMutablePath(); cloth.move(to: CGPoint(x: l, y: top)); cloth.addLine(to: CGPoint(x: r, y: top)); cloth.addLine(to: CGPoint(x: r, y: tails)); cloth.addLine(to: CGPoint(x: x, y: notch)); cloth.addLine(to: CGPoint(x: l, y: tails)); cloth.closeSubpath()
    c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -16), blur: 30, color: color(0, 0.5)); c.addPath(cloth); c.setFillColor(color(0xE9DCC0)); c.fillPath(); c.restoreGState()
    c.saveGState(); c.addPath(cloth); c.clip()
    gradient(c, [(0xF6ECD6, 0), (0xDCCAA6, 1)], from: CGPoint(x: 0, y: top), to: CGPoint(x: 0, y: tails))
    // Red field with a cream chevron, and a border that follows the cloth
    let field = CGMutablePath(); let m: CGFloat = 30
    field.move(to: CGPoint(x: l + m, y: top - m)); field.addLine(to: CGPoint(x: r - m, y: top - m)); field.addLine(to: CGPoint(x: r - m, y: tails + 48)); field.addLine(to: CGPoint(x: x, y: notch + 34)); field.addLine(to: CGPoint(x: l + m, y: tails + 48)); field.closeSubpath()
    c.addPath(field); c.clip(); gradient(c, [(0xC4392B, 0), (0x8E1F1A, 1)], from: CGPoint(x: 0, y: top), to: CGPoint(x: 0, y: tails))
    c.setFillColor(color(0xF6ECD6))
    let chevron = CGMutablePath(); let w: CGFloat = 78, cy: CGFloat = 470, rise: CGFloat = 128
    chevron.move(to: CGPoint(x: l, y: cy)); chevron.addLine(to: CGPoint(x: x, y: cy + rise)); chevron.addLine(to: CGPoint(x: r, y: cy)); chevron.addLine(to: CGPoint(x: r, y: cy - w)); chevron.addLine(to: CGPoint(x: x, y: cy + rise - w)); chevron.addLine(to: CGPoint(x: l, y: cy - w)); chevron.closeSubpath()
    c.addPath(chevron); c.fillPath()
    c.restoreGState()
    // Soft folds
    c.saveGState(); c.addPath(cloth); c.clip()
    for (fx, a) in [(l + 70, 0.10), (l + 196, 0.13), (r - 74, 0.10)] as [(CGFloat, CGFloat)] {
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [color(0, 0), color(0, a), color(0, 0)] as CFArray, locations: [0, 0.5, 1])!
        c.drawLinearGradient(g, start: CGPoint(x: fx - 44, y: 0), end: CGPoint(x: fx + 44, y: 0), options: [])
    }
    c.restoreGState()
    // Crossbar
    let bar = CGRect(x: 280, y: 714, width: 464, height: 26); c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -6), blur: 10, color: color(0, 0.4)); c.addPath(CGPath(roundedRect: bar, cornerWidth: 13, cornerHeight: 13, transform: nil)); c.setFillColor(color(0xB98341)); c.fillPath(); c.restoreGState()
    c.saveGState(); c.addPath(CGPath(roundedRect: bar, cornerWidth: 13, cornerHeight: 13, transform: nil)); c.clip(); gradient(c, [(0xF0CF8A, 0), (0x9C6B2E, 1)], from: CGPoint(x: 0, y: bar.maxY), to: CGPoint(x: 0, y: bar.minY)); c.restoreGState()
}

func png(_ size: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let c = NSGraphicsContext(bitmapImageRep: rep)!.cgContext; c.interpolationQuality = .high; c.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024); draw(c)
    return rep.representation(using: .png, properties: [:])!
}

let out = URL(fileURLWithPath: CommandLine.arguments[1]), set = FileManager.default.temporaryDirectory.appending(path: "icon-\(getpid()).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for n in [16, 32, 128, 256, 512] { try png(n).write(to: set.appending(path: "icon_\(n)x\(n).png")); try png(2 * n).write(to: set.appending(path: "icon_\(n)x\(n)@2x.png")) }
let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil"); p.arguments = ["-c", "icns", set.path, "-o", out.path]; try p.run(); p.waitUntilExit(); try? FileManager.default.removeItem(at: set); exit(p.terminationStatus)
