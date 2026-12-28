// Makes the app icon from the player's own disc (WEBLINK.ICO is the game's icon): swift disc_icon.swift <game folder> <out.iconset>
// The result goes in build/ only: the game's art is never part of this repository.
import AppKit

let game = CommandLine.arguments[1], out = CommandLine.arguments[2], fm = FileManager.default
guard let name = (try? fm.contentsOfDirectory(atPath: game))?.first(where: { $0.lowercased() == "weblink.ico" }),
      let rep = NSImage(contentsOfFile: "\(game)/\(name)")?.representations.max(by: { $0.pixelsWide < $1.pixelsWide }),
      let art = rep.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fputs("no WEBLINK.ICO in \(game)\n", stderr); exit(1)
}

func icon(_ px: Int) -> Data {
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let n = art.width
    if px < 4 * n {                             // small sizes: the plain picture, edge to edge
        c.interpolationQuality = px < n ? .high : .none
        c.draw(art, in: CGRect(x: 0, y: 0, width: px, height: px))
    } else {                                    // whole-number scaling keeps every pixel square; rounded like other Mac icons
        let side = CGFloat(n * Int(Double(px) * 0.82 / Double(n))), k = CGFloat(px) / 1024
        let box = CGRect(x: (CGFloat(px) - side) / 2, y: (CGFloat(px) - side) / 2, width: side, height: side)
        let tile = CGPath(roundedRect: box, cornerWidth: side * 0.2, cornerHeight: side * 0.2, transform: nil)
        c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 24 * k, color: CGColor(gray: 0, alpha: 0.35))
        c.addPath(tile); c.fillPath(); c.restoreGState()
        c.addPath(tile); c.clip()
        c.interpolationQuality = .none
        c.draw(art, in: box)
    }
    return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
}

try fm.createDirectory(atPath: out, withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] {
    try icon(s).write(to: URL(fileURLWithPath: "\(out)/icon_\(s)x\(s).png"))
    try icon(s * 2).write(to: URL(fileURLWithPath: "\(out)/icon_\(s)x\(s)@2x.png"))
}
