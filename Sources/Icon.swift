import AppKit

// Draw at each scale so the arrow remains crisp in Finder's list view.
var payload = Data()
func length(_ n: Int) -> Data {
    var size = UInt32(n).bigEndian
    return withUnsafeBytes(of: &size) { Data($0) }
}
let tags = ["icp4", "ic11", "icp5", "ic12", "ic07", "ic13", "ic08", "ic14", "ic09", "ic10"]
var tag = tags.makeIterator()

for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                      isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.current = context
        let ratio = CGFloat(pixels) / 1024
        context.cgContext.scaleBy(x: ratio, y: ratio)
        let tile = NSBezierPath(roundedRect: NSRect(x: 95, y: 95, width: 834, height: 834),
                                xRadius: 188, yRadius: 188)
        NSGradient(starting: NSColor(srgbRed: 0.14, green: 0.76, blue: 0.94, alpha: 1),
                   ending: NSColor(srgbRed: 0.16, green: 0.19, blue: 0.8, alpha: 1))!.draw(in: tile, angle: -65)
        NSColor.white.setStroke()
        let arrow = NSBezierPath()
        arrow.move(to: NSPoint(x: 322, y: 322))
        arrow.line(to: NSPoint(x: 700, y: 700))
        arrow.move(to: NSPoint(x: 365, y: 700))
        arrow.line(to: NSPoint(x: 700, y: 700))
        arrow.line(to: NSPoint(x: 700, y: 365))
        arrow.lineWidth = 98
        arrow.lineJoinStyle = .round
        arrow.lineCapStyle = .round
        arrow.stroke()
        NSGraphicsContext.restoreGraphicsState()
        let png = bitmap.representation(using: .png, properties: [:])!
        payload.append(Data(tag.next()!.utf8))
        payload.append(length(png.count + 8))
        payload.append(png)
    }
}
let icon = Data("icns".utf8) + length(payload.count + 8) + payload
try icon.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
