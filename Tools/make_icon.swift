// Draws the app icon and writes Resources/AppIcon.icns.
// Usage: swift Tools/make_icon.swift <output-dir>
import AppKit

let outputDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources")
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon-\(getpid()).iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255, blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
}

/// Draws in a 1024×1024 space with a top-left origin.
func drawIcon(in ctx: CGContext) {
    ctx.translateBy(x: 0, y: 1024)
    ctx.scaleBy(x: 1, y: -1)

    // Base plate (macOS icon grid: 824pt rounded square centred in 1024).
    let plate = CGRect(x: 100, y: 100, width: 824, height: 824)
    let platePath = CGPath(roundedRect: plate, cornerWidth: 186, cornerHeight: 186, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 14), blur: 30, color: color(0x000000, 0.35))
    ctx.addPath(platePath)
    ctx.setFillColor(color(0x2B2F8F))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(platePath)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [color(0x6A5CFF), color(0x2C7BF2), color(0x15B5D9)] as CFArray, locations: [0, 0.6, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 160, y: 100), end: CGPoint(x: 860, y: 924), options: [])
    // Spaces bar.
    let bar = CGPath(roundedRect: CGRect(x: 380, y: 168, width: 264, height: 46), cornerWidth: 23, cornerHeight: 23, transform: nil)
    ctx.addPath(bar)
    ctx.setFillColor(color(0xFFFFFF, 0.28))
    ctx.fillPath()
    ctx.restoreGState()

    func window(_ rect: CGRect, accent: UInt32, alpha: CGFloat = 1) {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 12), blur: 26, color: color(0x0A0A3A, 0.38))
        let path = CGPath(roundedRect: rect, cornerWidth: 26, cornerHeight: 26, transform: nil)
        ctx.addPath(path)
        ctx.setFillColor(color(0xFFFFFF, alpha))
        ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 26, cornerHeight: 26, transform: nil))
        ctx.clip()
        ctx.setFillColor(color(0xE9ECF5, alpha))
        ctx.fill(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: 46))
        for (i, dot) in [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated() {
            ctx.setFillColor(color(UInt32(dot), alpha))
            ctx.fillEllipse(in: CGRect(x: rect.minX + 24 + CGFloat(i) * 30, y: rect.minY + 15, width: 17, height: 17))
        }
        ctx.setFillColor(color(accent, 0.85 * alpha))
        ctx.fill(CGRect(x: rect.minX + 30, y: rect.minY + 78, width: rect.width * 0.55, height: 22))
        ctx.setFillColor(color(0xC9CEDD, alpha))
        ctx.fill(CGRect(x: rect.minX + 30, y: rect.minY + 118, width: rect.width - 60, height: 16))
        ctx.fill(CGRect(x: rect.minX + 30, y: rect.minY + 148, width: rect.width * 0.7, height: 16))
        ctx.restoreGState()
    }

    window(CGRect(x: 172, y: 282, width: 330, height: 232), accent: 0x6A5CFF, alpha: 0.9)
    window(CGRect(x: 538, y: 262, width: 318, height: 252), accent: 0x15B5D9, alpha: 0.9)
    let front = CGRect(x: 318, y: 520, width: 404, height: 290)
    window(front, accent: 0x2C7BF2)

    // The ✕ badge on the front window's corner.
    let center = CGPoint(x: front.minX + 6, y: front.minY + 6)
    let radius: CGFloat = 70
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 8), blur: 18, color: color(0x000000, 0.45))
    ctx.setFillColor(color(0x1E1E22))
    ctx.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    ctx.restoreGState()
    ctx.setStrokeColor(color(0xFFFFFF))
    ctx.setLineWidth(11)
    ctx.strokeEllipse(in: CGRect(x: center.x - radius + 5.5, y: center.y - radius + 5.5, width: radius * 2 - 11, height: radius * 2 - 11))
    ctx.setLineCap(.round)
    ctx.setLineWidth(17)
    let arm: CGFloat = 25
    ctx.move(to: CGPoint(x: center.x - arm, y: center.y - arm))
    ctx.addLine(to: CGPoint(x: center.x + arm, y: center.y + arm))
    ctx.move(to: CGPoint(x: center.x - arm, y: center.y + arm))
    ctx.addLine(to: CGPoint(x: center.x + arm, y: center.y - arm))
    ctx.strokePath()
}

let master = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4,
                              hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: master)
drawIcon(in: NSGraphicsContext.current!.cgContext)
NSGraphicsContext.restoreGraphicsState()
let masterImage = NSImage(size: NSSize(width: 1024, height: 1024))
masterImage.addRepresentation(master)

for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let pixels = points * scale
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    masterImage.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    NSGraphicsContext.restoreGraphicsState()
    let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
    try rep.representation(using: .png, properties: [:])!.write(to: iconset.appendingPathComponent(name))
}

try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path, "-o", outputDir.appendingPathComponent("AppIcon.icns").path]
try task.run()
task.waitUntilExit()
try? master.representation(using: .png, properties: [:])?.write(to: outputDir.appendingPathComponent("AppIcon-1024.png"))
try? FileManager.default.removeItem(at: iconset)
print(task.terminationStatus == 0 ? "wrote \(outputDir.appendingPathComponent("AppIcon.icns").path)" : "iconutil failed")
exit(task.terminationStatus)
