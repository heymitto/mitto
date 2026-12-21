// Draws the app icons from the shared mark (app/Sources/Mark.swift): gold heraldic wings on deep royal violet.
// Run from the repo root (swiftc wants the top-level file named main.swift):
//   cp tools/make_icons.swift /tmp/main.swift && swiftc app/Sources/Mark.swift /tmp/main.swift -o /tmp/make_icons && /tmp/make_icons
import AppKit

let cs = CGColorSpace(name: CGColorSpace.sRGB)!
func context(_ n: Int) -> CGContext {
    CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}
func save(_ img: CGImage, _ path: String, size n: Int) {
    let ctx = context(n)
    ctx.interpolationQuality = .high
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: n, height: n))
    try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

/// The art inside `body` of a 1024 canvas: violet lit from above, gold mark with a soft shadow.
func art(body: CGRect, mac: Bool) -> CGImage {
    let ctx = context(1024)
    if mac {  // macOS shape: a rounded square with the standard margin and shadow
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: CGColor(gray: 0, alpha: 0.35))
        ctx.addPath(CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)); ctx.setFillColor(.black); ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)); ctx.clip()
    }
    let bg = CGGradient(colorsSpace: cs, colors: [CGColor(srgbRed: 0.24, green: 0.17, blue: 0.5, alpha: 1), CGColor(srgbRed: 0.07, green: 0.05, blue: 0.2, alpha: 1)] as CFArray, locations: [0, 1])!
    let k = body.width / 1024
    ctx.drawRadialGradient(bg, startCenter: CGPoint(x: body.midX, y: body.minY + 700 * k), startRadius: 0,
                           endCenter: CGPoint(x: body.midX, y: body.minY + 600 * k), endRadius: 760 * k, options: [.drawsAfterEndLocation])
    let mark = context(1024)
    mark.translateBy(x: body.minX + 92 * k, y: body.minY + 160 * k); mark.scaleBy(x: 8.4 * k, y: 8.4 * k)
    let gold = CGGradient(colorsSpace: cs, colors: [CGColor(srgbRed: 1, green: 0.93, blue: 0.68, alpha: 1), CGColor(srgbRed: 0.91, green: 0.72, blue: 0.33, alpha: 1), CGColor(srgbRed: 0.62, green: 0.42, blue: 0.14, alpha: 1)] as CFArray, locations: [0, 0.5, 1])!
    Mark.draw(mark, detail: 7, gap: 0.55) { c, p in
        c.saveGState(); c.addPath(p); c.clip()
        let b = p.boundingBoxOfPath
        c.drawLinearGradient(gold, start: CGPoint(x: b.minX, y: b.maxY), end: CGPoint(x: b.maxX, y: b.minY), options: [])
        c.restoreGState()
    }
    ctx.setShadow(offset: CGSize(width: 0, height: -14 * k), blur: 40 * k, color: CGColor(srgbRed: 0, green: 0, blue: 0.05, alpha: 0.55))
    ctx.draw(mark.makeImage()!, in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
    return ctx.makeImage()!
}

func write(_ text: String, _ path: String) { try! text.write(toFile: path, atomically: true, encoding: .utf8) }
let fm = FileManager.default
let catalogs = ["app/Assets.xcassets", "ble_link/ios/Assets.xcassets"]
for c in catalogs {
    try! fm.createDirectory(atPath: c + "/AppIcon.appiconset", withIntermediateDirectories: true)
    write(#"{"info":{"author":"xcode","version":1}}"#, c + "/Contents.json")
}

// iPhone: one full-bleed square; iOS rounds the corners.
save(art(body: CGRect(x: 0, y: 0, width: 1024, height: 1024), mac: false), "ble_link/ios/Assets.xcassets/AppIcon.appiconset/icon-1024.png", size: 1024)
write(#"{"images":[{"filename":"icon-1024.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}"#,
      "ble_link/ios/Assets.xcassets/AppIcon.appiconset/Contents.json")

// Mac: every size, from one 1024 drawing.
let mac = art(body: CGRect(x: 100, y: 100, width: 824, height: 824), mac: true)
var images: [String] = []
for pt in [16, 32, 128, 256, 512] {
    for s in [1, 2] {
        let name = "icon-\(pt)@\(s)x.png"
        save(mac, "app/Assets.xcassets/AppIcon.appiconset/" + name, size: pt * s)
        images.append(#"{"filename":"\#(name)","idiom":"mac","scale":"\#(s)x","size":"\#(pt)x\#(pt)"}"#)
    }
}
write(#"{"images":[\#(images.joined(separator: ","))],"info":{"author":"xcode","version":1}}"#, "app/Assets.xcassets/AppIcon.appiconset/Contents.json")
print("Icons written.")
