// Draws Resources/AppIcon.icns: `swift scripts/icon.swift` from the project root. Only needed when the design changes.
import AppKit

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let t = NSAffineTransform(); t.scale(by: CGFloat(px) / 1024); t.concat()

    let plate = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: NSColor(red: 0.20, green: 0.22, blue: 0.29, alpha: 1),
               ending: NSColor(red: 0.08, green: 0.09, blue: 0.13, alpha: 1))!.draw(in: plate, angle: -90)

    let c = NSPoint(x: 512, y: 512)
    for i in 0..<8 {
        let mid = 90 - CGFloat(i) * 45
        let p = NSBezierPath()
        p.appendArc(withCenter: c, radius: 320, startAngle: mid - 19, endAngle: mid + 19)
        p.appendArc(withCenter: c, radius: 200, startAngle: mid + 17, endAngle: mid - 17, clockwise: true)
        p.close()
        (i == 1 ? NSColor(red: 1.0, green: 0.62, blue: 0.20, alpha: 1) : NSColor(white: 1, alpha: 0.20)).setFill()
        p.fill()
    }
    let knob = NSBezierPath(ovalIn: NSRect(x: 372, y: 372, width: 280, height: 280))
    NSGradient(starting: NSColor(white: 0.97, alpha: 1), ending: NSColor(white: 0.72, alpha: 1))!.draw(in: knob, angle: -90)
    // The knob's marker points at the highlighted slice.
    let mark = NSBezierPath()
    mark.move(to: NSPoint(x: 512 + 50, y: 512 + 50)); mark.line(to: NSPoint(x: 512 + 84, y: 512 + 84))
    mark.lineWidth = 24; mark.lineCapStyle = .round
    NSColor(red: 0.95, green: 0.48, blue: 0.10, alpha: 1).setStroke(); mark.stroke()
    return rep.representation(using: .png, properties: [:])!
}

let set = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: set)
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] {
    try draw(s).write(to: set.appendingPathComponent("icon_\(s)x\(s).png"))
    try draw(s * 2).write(to: set.appendingPathComponent("icon_\(s)x\(s)@2x.png"))
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", "Resources/AppIcon.icns"]
try p.run(); p.waitUntilExit()
try draw(256).write(to: URL(fileURLWithPath: "docs/icon.png"))
exit(p.terminationStatus)
