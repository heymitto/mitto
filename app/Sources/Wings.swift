import AppKit

/// The menu bar mark (the one picked in Settings › General, wings by default), solid while watching, faded while paused.
/// A template image, so macOS tints it for light and dark bars.
enum Wings {
    private static var cache: [String: NSImage] = [:]  // the menu bar label redraws on every change the app publishes

    static func image(_ style: Mark.Style = .wings, paused: Bool = false, sign: Bool = false) -> NSImage {
        let key = "\(style.rawValue)-\(paused)-\(sign)"
        if let hit = cache[key] { return hit }
        let out = draw(style, paused: paused, sign: sign)
        cache[key] = out
        return out
    }

    /// The creature marks (Or 12-24 "keep the wings and make a creature icons as well"): the app icon's own lines,
    /// thickened to read at 22 pt, from the app icon.
    private static func bitmap(_ style: Mark.Style) -> CGImage? {
        let name = style == .mitto ? "MarkMitto" : style == .mittoFilled ? "MarkMittoFilled" : nil
        return name.flatMap { NSImage(named: $0) }.flatMap { $0.cgImage(forProposedRect: nil, context: nil, hints: nil) }
    }

    private static func draw(_ style: Mark.Style, paused: Bool, sign: Bool) -> NSImage {
        let size = NSSize(width: 22, height: 17.6), scale: CGFloat = 4
        let ctx = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
                            bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        if let mark = bitmap(style) {  // centred, full width
            let h = CGFloat(mark.height) * CGFloat(ctx.width) / CGFloat(mark.width)
            ctx.draw(mark, in: CGRect(x: 0, y: (CGFloat(ctx.height) - h) / 2, width: CGFloat(ctx.width), height: h))
        }
        ctx.scaleBy(x: size.width * scale / 100, y: size.height * scale / 80)
        Mark.draw(ctx, detail: 5, style: style, gap: 1.6) { c, p in c.addPath(p); c.setFillColor(.black); c.fillPath() }
        // one finished bitmap, then faded as a whole, so the cut lines between feathers never show darker overlaps
        let out = NSImage(size: size, flipped: false) { r in
            NSImage(cgImage: ctx.makeImage()!, size: size).draw(in: r, from: .zero, operation: .sourceOver, fraction: paused ? (sign ? 0.3 : 0.4) : 1)
            if sign {  // a pause sign over the faded mark, solid, so it reads at a glance
                NSColor.black.setFill()
                NSBezierPath(roundedRect: NSRect(x: r.midX - 4, y: r.midY - 5, width: 3, height: 10), xRadius: 1, yRadius: 1).fill()
                NSBezierPath(roundedRect: NSRect(x: r.midX + 1, y: r.midY - 5, width: 3, height: 10), xRadius: 1, yRadius: 1).fill()
            }
            return true
        }
        out.isTemplate = true
        out.accessibilityDescription = paused ? "Mitto, paused" : "Mitto"
        return out
    }
}
