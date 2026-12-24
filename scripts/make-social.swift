// Draws docs/social.png, the picture GitHub shows when somebody shares the link. Run: swift scripts/make-social.swift
import AppKit

let w = 1280.0, h = 640.0, root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let shot = NSImage(contentsOf: root.appending(path: "docs/home.png"))!, icon = NSImage(contentsOf: root.appending(path: "docs/icon.png"))!
func color(_ hex: Int, _ a: Double = 1) -> NSColor { NSColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: a) }
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w), pixelsHigh: Int(h), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep); NSGraphicsContext.current!.imageInterpolation = .high
NSGradient(colorsAndLocations: (color(0x171110), 0), (color(0x48211F), 0.62), (color(0x7E3B2B), 1))!.draw(in: NSRect(x: 0, y: 0, width: w, height: h), angle: -28)
// The app's window, running off the right edge
let size = NSSize(width: 800, height: 800 * shot.size.height / shot.size.width), place = NSRect(x: 590, y: (h - size.height) / 2, width: size.width, height: size.height)
NSGraphicsContext.saveGraphicsState(); let shadow = NSShadow(); shadow.shadowColor = .black.withAlphaComponent(0.55); shadow.shadowBlurRadius = 40; shadow.shadowOffset = NSSize(width: 0, height: -14); shadow.set()
shot.draw(in: place); NSGraphicsContext.restoreGraphicsState()
icon.draw(in: NSRect(x: 64, y: 446, width: 112, height: 112))
func text(_ s: String, _ font: NSFont, _ c: NSColor, _ box: NSRect) { let p = NSMutableParagraphStyle(); p.lineHeightMultiple = 1.05; NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: c, .paragraphStyle: p]).draw(with: box, options: .usesLineFragmentOrigin) }
let serif = NSFont(descriptor: NSFont.systemFont(ofSize: 60, weight: .bold).fontDescriptor.withDesign(.serif)!, size: 60)!
text("BannerlordML", serif, color(0xF4E9D8), NSRect(x: 62, y: 344, width: 520, height: 80))
text("Play and mod Mount & Blade II: Bannerlord on Apple silicon Macs.", .systemFont(ofSize: 29, weight: .medium), color(0xDCCDB9), NSRect(x: 64, y: 196, width: 470, height: 130))
text("Free and open source. An unofficial fan project.", .systemFont(ofSize: 21), color(0xDCCDB9, 0.85), NSRect(x: 64, y: 118, width: 470, height: 60))
NSGraphicsContext.restoreGraphicsState()
try rep.representation(using: .png, properties: [:])!.write(to: root.appending(path: "docs/social.png"))
