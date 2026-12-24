// Draws Resources/Sill.icns: the sun low behind a window ledge. Run with: swift scripts/icon.swift
import AppKit
let set = FileManager.default.temporaryDirectory.appendingPathComponent("Sill.iconset")
try? FileManager.default.removeItem(at: set)
try! FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
func c(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px) / 1024
    let t = NSAffineTransform(); t.scale(by: s); t.concat()
    let body = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    body.addClip()
    NSGradient(colors: [c(0.10, 0.14, 0.27), c(0.36, 0.27, 0.42), c(0.88, 0.50, 0.33), c(0.99, 0.76, 0.44)], atLocations: [0, 0.42, 0.78, 1], colorSpace: .sRGB)!.draw(in: NSRect(x: 100, y: 300, width: 824, height: 624), angle: -90)
    NSGradient(colors: [c(1, 0.85, 0.55, 0.75), c(1, 0.75, 0.45, 0)])!.draw(fromCenter: NSPoint(x: 512, y: 330), radius: 0, toCenter: NSPoint(x: 512, y: 330), radius: 420, options: [])
    c(1, 0.94, 0.78).setFill(); NSBezierPath(ovalIn: NSRect(x: 352, y: 170, width: 320, height: 320)).fill()
    // The ledge, with the light falling across it.
    NSGradient(colors: [c(0.97, 0.95, 0.92), c(0.80, 0.76, 0.74)])!.draw(in: NSRect(x: 100, y: 100, width: 824, height: 226), angle: -90)
    let glow = NSBezierPath(); glow.move(to: NSPoint(x: 390, y: 326)); glow.line(to: NSPoint(x: 634, y: 326)); glow.line(to: NSPoint(x: 760, y: 100)); glow.line(to: NSPoint(x: 264, y: 100)); glow.close()
    c(1, 0.72, 0.36, 0.45).setFill(); glow.fill()
    c(1, 1, 1, 0.8).setFill(); NSRect(x: 100, y: 318, width: 824, height: 8).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
for n in [16, 32, 128, 256, 512] { try! draw(n).write(to: set.appendingPathComponent("icon_\(n)x\(n).png")); try! draw(n * 2).write(to: set.appendingPathComponent("icon_\(n)x\(n)@2x.png")) }
let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil"); p.arguments = ["-c", "icns", set.path, "-o", "Resources/Sill.icns"]; try! p.run(); p.waitUntilExit()
try! draw(512).write(to: FileManager.default.temporaryDirectory.appendingPathComponent("sill-icon.png"))
