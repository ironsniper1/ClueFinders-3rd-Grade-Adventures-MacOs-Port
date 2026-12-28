// Draws the app icon (original art, nothing from the game): swift macos/icon.swift <out.iconset>
// Then: iconutil -c icns -o macos/AppIcon.icns <out.iconset>
import AppKit

func rgb(_ h: Int) -> CGColor { CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1) }
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func gradient(_ c: CGContext, _ top: Int, _ bottom: Int, _ y1: CGFloat, _ y0: CGFloat) {
    let g = CGGradient(colorsSpace: space, colors: [rgb(top), rgb(bottom)] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(g, start: CGPoint(x: 0, y: y1), end: CGPoint(x: 0, y: y0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

func scene(_ c: CGContext) {                    // sunset, hills and a stepped temple, on a 1024 grid
    gradient(c, 0x1f6f8b, 0xffc65c, 924, 380)
    c.setFillColor(rgb(0xfff0b8)); c.fillEllipse(in: CGRect(x: 560, y: 610, width: 230, height: 230))
    func hill(_ color: Int, _ y: CGFloat, _ a: CGFloat, _ b: CGFloat) {
        c.move(to: CGPoint(x: 0, y: 0)); c.addLine(to: CGPoint(x: 0, y: y))
        c.addCurve(to: CGPoint(x: 1024, y: y), control1: CGPoint(x: 340, y: y + a), control2: CGPoint(x: 680, y: y + b))
        c.addLine(to: CGPoint(x: 1024, y: 0)); c.closePath(); c.setFillColor(rgb(color)); c.fillPath()
    }
    hill(0x3f8f5f, 500, 110, -60)
    for i in 0..<5 {                            // temple tiers, bottom to top
        let w = 600 - CGFloat(i) * 104, y = 390 + CGFloat(i) * 72
        c.setFillColor(rgb(0xb8793f)); c.fill(CGRect(x: 420 - w / 2, y: y, width: w, height: 73))
        c.setFillColor(rgb(0xe0a45c)); c.fill(CGRect(x: 420 - w / 2, y: y + 52, width: w, height: 21))
    }
    c.setFillColor(rgb(0x7a4a26)); c.fill(CGRect(x: 375, y: 390, width: 90, height: 288))
    c.setFillColor(rgb(0x3a2114)); c.fill(CGRect(x: 387, y: 678, width: 66, height: 52))
    hill(0x1f6b45, 380, -30, 110)
    hill(0x124a34, 230, 110, -30)
}

func icon(_ px: Int) -> Data {
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    c.interpolationQuality = .high
    let k = CGFloat(px) / 1024                  // shadows are in pixels, not grid units
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil)
    c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 24 * k, color: CGColor(gray: 0, alpha: 0.35))
    c.addPath(tile); c.setFillColor(rgb(0x124a34)); c.fillPath(); c.restoreGState()
    c.saveGState(); c.addPath(tile); c.clip()
    scene(c)

    // the magnifying glass
    let m = CGPoint(x: 590, y: 430), r: CGFloat = 205
    c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -14 * k), blur: 30 * k, color: CGColor(gray: 0, alpha: 0.5))
    c.setLineCap(.round)
    c.setStrokeColor(rgb(0x5a2a1a)); c.setLineWidth(96)
    c.move(to: CGPoint(x: m.x + 190, y: m.y - 190)); c.addLine(to: CGPoint(x: 838, y: 182)); c.strokePath()
    c.setStrokeColor(rgb(0xf2b632)); c.setLineWidth(62)
    c.strokeEllipse(in: CGRect(x: m.x - r, y: m.y - r, width: 2 * r, height: 2 * r)); c.restoreGState()
    c.setLineCap(.round); c.setStrokeColor(rgb(0x9c4a2c)); c.setLineWidth(50)
    c.move(to: CGPoint(x: m.x + 198, y: m.y - 198)); c.addLine(to: CGPoint(x: 834, y: 186)); c.strokePath()
    let lens = CGRect(x: m.x - r + 28, y: m.y - r + 28, width: 2 * r - 56, height: 2 * r - 56)
    c.saveGState(); c.addEllipse(in: lens); c.clip()
    gradient(c, 0xfffbe6, 0xffe08a, lens.maxY, lens.minY)
    let f = NSFont.systemFont(ofSize: 350, weight: .black)
    let rounded = NSFont(descriptor: f.fontDescriptor.withDesign(.rounded) ?? f.fontDescriptor, size: 350) ?? f
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: "3", attributes: [.font: rounded, .foregroundColor: NSColor(cgColor: rgb(0x14614a))!]))
    let b = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    c.textPosition = CGPoint(x: m.x - b.midX, y: m.y - b.midY); CTLineDraw(line, c)
    c.restoreGState()
    c.setStrokeColor(CGColor(gray: 1, alpha: 0.65)); c.setLineWidth(20)       // glint
    c.addArc(center: m, radius: r - 58, startAngle: 1.9, endAngle: 2.7, clockwise: false); c.strokePath()
    c.setStrokeColor(rgb(0xffe08a)); c.setLineWidth(12)
    c.addArc(center: m, radius: r + 16, startAngle: 0.6, endAngle: 2.7, clockwise: false); c.strokePath()
    c.restoreGState()
    return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
}

let out = CommandLine.arguments[1]
try! FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] {
    try! icon(s).write(to: URL(fileURLWithPath: "\(out)/icon_\(s)x\(s).png"))
    try! icon(s * 2).write(to: URL(fileURLWithPath: "\(out)/icon_\(s)x\(s)@2x.png"))
}
