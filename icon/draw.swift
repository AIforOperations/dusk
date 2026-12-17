// Draws the Dusk icon: a half sun on the horizon, graphite tile. Usage: swift draw.swift out.iconset
import AppKit
let out = CommandLine.arguments[1]
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
let sp = CGColorSpace(name: CGColorSpace.displayP3)!
func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(colorSpace: sp, components: [r, g, b, a])! }
func grad(_ cs: [CGColor], _ l: [CGFloat]) -> CGGradient { CGGradient(colorsSpace: sp, colors: cs as CFArray, locations: l)! }
func draw(_ px: Int) -> Data {
    let x = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: sp,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    x.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186).cgPath
    x.saveGState(); x.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: c(0, 0, 0, 0.35))
    x.addPath(tile); x.setFillColor(c(0.06, 0.06, 0.07)); x.fillPath(); x.restoreGState()
    x.saveGState(); x.addPath(tile); x.clip()
    x.drawLinearGradient(grad([c(0.20, 0.19, 0.215), c(0.095, 0.09, 0.105), c(0.04, 0.038, 0.047)], [0, 0.55, 1]),
                         start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    let h: CGFloat = 430, mid = CGPoint(x: 512, y: h), rad: CGFloat = 216
    // glow above the horizon
    x.saveGState(); x.clip(to: CGRect(x: 100, y: h, width: 824, height: 500))
    x.drawRadialGradient(grad([c(1, 0.52, 0.30, 0.55), c(0.98, 0.42, 0.42, 0.16), c(0.98, 0.4, 0.5, 0)], [0, 0.5, 1]),
                         startCenter: mid, startRadius: rad * 0.7, endCenter: mid, endRadius: 450, options: [])
    x.addEllipse(in: CGRect(x: mid.x - rad, y: mid.y - rad, width: rad * 2, height: rad * 2)); x.clip()
    x.drawLinearGradient(grad([c(1, 0.80, 0.42), c(1, 0.57, 0.27), c(0.98, 0.40, 0.47)], [0, 0.5, 1]),
                         start: CGPoint(x: 512, y: h + rad), end: CGPoint(x: 512, y: h), options: [])
    x.restoreGState()
    // reflection: three bars that get shorter and fainter
    for (i, w) in [CGFloat(400), 270, 140].enumerated() {
        let y = h - 62 - CGFloat(i) * 62
        x.saveGState()
        x.addPath(CGPath(roundedRect: CGRect(x: 512 - w / 2, y: y, width: w, height: 24), cornerWidth: 12, cornerHeight: 12, transform: nil)); x.clip()
        let a = [0.85, 0.50, 0.26][i]
        x.drawLinearGradient(grad([c(1, 0.60, 0.30, a), c(0.98, 0.42, 0.50, a)], [0, 1]),
                             start: CGPoint(x: 512 - w / 2, y: y), end: CGPoint(x: 512 + w / 2, y: y), options: [])
        x.restoreGState()
    }
    // light on the top edge
    x.addPath(tile); x.setLineWidth(6); x.replacePathWithStrokedPath(); x.clip()
    x.drawLinearGradient(grad([c(1, 1, 1, 0.38), c(1, 1, 1, 0.05), c(1, 1, 1, 0.02)], [0, 0.5, 1]),
                         start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    x.restoreGState()
    return NSBitmapImageRep(cgImage: x.makeImage()!).representation(using: .png, properties: [:])!
}
for s in [16, 32, 128, 256, 512] {
    try! draw(s).write(to: URL(fileURLWithPath: "\(out)/icon_\(s)x\(s).png"))
    try! draw(s * 2).write(to: URL(fileURLWithPath: "\(out)/icon_\(s)x\(s)@2x.png"))
}
