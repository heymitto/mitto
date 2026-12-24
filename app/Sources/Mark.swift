import CoreGraphics
import Foundation

/// The mark of Mitto: a heraldic pair of raised wings (Or 12-18: "more royal", then "no crown, just these
/// wings"). Drawn in code so the menu bar mark and the app icons share one shape. Unit space: 100 wide x 80 tall, y up.
/// Menu bar: detail 5, flat. App icons: detail 7, gold (tools/make_icons.swift).
enum Mark {
    static func feather(base: CGPoint, angle: CGFloat, length: CGFloat, width: CGFloat) -> CGPath {
        let p = CGMutablePath()
        let w = width / 2
        p.move(to: CGPoint(x: 0, y: -w))
        p.addCurve(to: CGPoint(x: length, y: w * 0.15), control1: CGPoint(x: length * 0.55, y: -w * 1.05), control2: CGPoint(x: length * 0.92, y: -w * 0.5))
        p.addCurve(to: CGPoint(x: 0, y: w), control1: CGPoint(x: length * 0.85, y: w * 0.9), control2: CGPoint(x: length * 0.5, y: w * 1.1))
        p.addArc(center: .zero, radius: w, startAngle: .pi / 2, endAngle: 3 * .pi / 2, clockwise: false)
        p.closeSubpath()
        var t = CGAffineTransform(translationX: base.x, y: base.y).rotated(by: angle * .pi / 180)
        return p.copy(using: &t)!
    }

    /// One wing (the right one), built like a real one: an arm from the shoulder up and out to the wrist, flight
    /// feathers fanned along it (inner ones hang down and out, outer ones sweep up), and a scalloped band of
    /// coverts over their roots. Outer feathers drawn first so inner ones lie on top.
    static func wing(detail: Int) -> [CGPath] {
        let n = detail
        let s = CGPoint(x: 55, y: 30), w = CGPoint(x: 73, y: 54)
        var out: [CGPath] = []
        for i in (0..<n).reversed() {
            let t = CGFloat(i) / CGFloat(n - 1)
            let base = CGPoint(x: s.x + (w.x - s.x) * t, y: s.y + (w.y - s.y) * t)
            out.append(feather(base: base, angle: -72 + 112 * t, length: 21 + 13 * t, width: n > 5 ? 7.5 : 9.5))
        }
        // coverts: a band along the arm, smooth on top, its lower edge scalloped by small rounded feathers
        let band = CGMutablePath()
        band.move(to: s); band.addLine(to: w)
        let arm = band.copy(strokingWithWidth: n > 5 ? 8.5 : 7.5, lineCap: .round, lineJoin: .round, miterLimit: 4)
        var lump: CGPath = arm
        let m = n > 5 ? 4 : 3
        let len = hypot(w.x - s.x, w.y - s.y), nx = (w.y - s.y) / len, ny = -(w.x - s.x) / len  // normal pointing down-out
        for i in 0..<m {
            let t = 0.12 + 0.76 * CGFloat(i) / CGFloat(max(1, m - 1))
            let c = CGPoint(x: s.x + (w.x - s.x) * t + nx * 4, y: s.y + (w.y - s.y) * t + ny * 4)
            lump = lump.union(CGPath(ellipseIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8), transform: nil))
        }
        let band2 = lump
        out.append(band2)
        return out
    }

    /// The menu bar marks a person can pick in Settings › General (Or 12-18: "add more options ... think about guard,
    /// shield, angel"). Wings is the app icon and the default.
    enum Style: String, CaseIterable, Identifiable {
        case wings, mitto, mittoFilled, angel, guardian, shield, feather, watcher, heart, haloShield, figure, wing
        var id: String { rawValue }
        var name: String {
            switch self {
            case .wings: "Wings"
            case .mitto: "Mitto"
            case .mittoFilled: "Mitto, filled"
            case .angel: "Angel"
            case .guardian: "Guard"
            case .shield: "Shield"
            case .feather: "Feather"
            case .watcher: "Watching eye"
            case .heart: "Winged heart"
            case .haloShield: "Shield with halo"
            case .figure: "Little angel"
            case .wing: "One wing"
            }
        }
    }

    /// A heraldic shield: flat top, straight sides, curving to a point.
    static func shieldPath(_ r: CGRect) -> CGPath {
        let p = CGMutablePath(), mid = r.midX, k = r.height
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - k * 0.42))
        p.addCurve(to: CGPoint(x: mid, y: r.minY), control1: CGPoint(x: r.maxX, y: r.minY + k * 0.25), control2: CGPoint(x: mid + r.width * 0.2, y: r.minY + k * 0.08))
        p.addCurve(to: CGPoint(x: r.minX, y: r.maxY - k * 0.42), control1: CGPoint(x: mid - r.width * 0.2, y: r.minY + k * 0.08), control2: CGPoint(x: r.minX, y: r.minY + k * 0.25))
        p.closeSubpath()
        return p
    }

    /// A single feather, as a shape and the parts cut out of it: the quill down its middle and two splits in the vane,
    /// plus the bare stem below the vane.
    static func quill(base: CGPoint, angle: CGFloat, length: CGFloat, width: CGFloat) -> (CGPath, [CGPath]) {
        let r = angle * .pi / 180, dx = cos(r), dy = sin(r)
        func at(_ t: CGFloat, _ side: CGFloat = 0) -> CGPoint {
            CGPoint(x: base.x + dx * length * t - dy * side * width, y: base.y + dy * length * t + dx * side * width)
        }
        let stem = CGMutablePath(); stem.move(to: at(-0.16)); stem.addLine(to: at(0.02))
        let body = feather(base: at(0.04), angle: angle, length: length * 0.96, width: width)
            .union(stem.copy(strokingWithWidth: width * 0.13, lineCap: .round, lineJoin: .round, miterLimit: 4))
        let spine = CGMutablePath(); spine.move(to: at(0.06)); spine.addLine(to: at(0.8))
        var cuts = [spine.copy(strokingWithWidth: width * 0.1, lineCap: .round, lineJoin: .round, miterLimit: 4)]
        for (t, side) in [(0.36, 1.0), (0.56, -1.0)] as [(CGFloat, CGFloat)] {
            let split = CGMutablePath(); split.move(to: at(t)); split.addLine(to: at(t + 0.13, side * 0.62))
            cuts.append(split.copy(strokingWithWidth: width * 0.09, lineCap: .butt, lineJoin: .round, miterLimit: 4))
        }
        return (body, cuts)
    }

    static func heartPath(center c: CGPoint, size s: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: c.x, y: c.y - s * 0.5))
        p.addCurve(to: CGPoint(x: c.x - s * 0.5, y: c.y + s * 0.12), control1: CGPoint(x: c.x - s * 0.12, y: c.y - s * 0.3), control2: CGPoint(x: c.x - s * 0.5, y: c.y - s * 0.18))
        p.addArc(center: CGPoint(x: c.x - s * 0.25, y: c.y + s * 0.14), radius: s * 0.25, startAngle: .pi, endAngle: 0.1, clockwise: true)
        p.addArc(center: CGPoint(x: c.x + s * 0.25, y: c.y + s * 0.14), radius: s * 0.25, startAngle: .pi - 0.1, endAngle: 0, clockwise: true)
        p.addCurve(to: CGPoint(x: c.x, y: c.y - s * 0.5), control1: CGPoint(x: c.x + s * 0.5, y: c.y - s * 0.18), control2: CGPoint(x: c.x + s * 0.12, y: c.y - s * 0.3))
        p.closeSubpath()
        return p
    }

    static func ring(_ r: CGRect, _ width: CGFloat) -> CGPath {
        CGPath(ellipseIn: r, transform: nil).copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 4)
    }

    /// All shapes in draw order: (path, cut). A cut shape is erased instead of filled.
    static func shapes(detail: Int, style: Style = .wings) -> [(CGPath, Bool)] {
        var all: [(CGPath, Bool)] = []
        func wings(_ k: CGFloat = 1, dy: CGFloat = 0) {
            var fit = CGAffineTransform(translationX: 50, y: 40 + dy).scaledBy(x: k, y: k).translatedBy(x: -50, y: -40)
            let right = wing(detail: detail).map { $0.copy(using: &fit)! }
            var mirror = CGAffineTransform(translationX: 100, y: 0).scaledBy(x: -1, y: 1)
            all += right.map { ($0, false) } + right.map { ($0.copy(using: &mirror)!, false) }
        }
        switch style {
        case .wings:
            wings()
        case .angel:  // the wings under a halo
            wings(0.92, dy: -4)
            let halo = CGPath(ellipseIn: CGRect(x: 37, y: 62, width: 26, height: 9), transform: nil)
            all.append((halo.copy(strokingWithWidth: 4, lineCap: .round, lineJoin: .round, miterLimit: 4), false))
        case .guardian:  // a shield held between the wings
            wings(0.88, dy: 6)
            all.append((shieldPath(CGRect(x: 34, y: 2, width: 32, height: 56)), false))
        case .shield:  // a shield with a feather cut out of it
            all.append((shieldPath(CGRect(x: 27, y: 2, width: 46, height: 74)), false))
            let (f, _) = quill(base: CGPoint(x: 42, y: 20), angle: 66, length: 50, width: 15)
            all.append((f, true))  // the feather shows as the bar behind the shield
        case .watcher:  // a watching eye between the wings: the guard that sees
            wings(0.96, dy: -2)
            let eye = CGMutablePath()
            eye.move(to: CGPoint(x: 37, y: 60))
            eye.addQuadCurve(to: CGPoint(x: 63, y: 60), control: CGPoint(x: 50, y: 74))
            eye.addQuadCurve(to: CGPoint(x: 37, y: 60), control: CGPoint(x: 50, y: 46))
            eye.closeSubpath()
            all.append((eye, false))
            all.append((CGPath(ellipseIn: CGRect(x: 45, y: 55, width: 10, height: 10), transform: nil), true))
            all.append((CGPath(ellipseIn: CGRect(x: 47, y: 57, width: 6, height: 6), transform: nil), false))
        case .heart:  // a heart carried on the wings
            wings(0.92, dy: 4)
            all.append((heartPath(center: CGPoint(x: 50, y: 40), size: 34), false))
        case .haloShield:  // a plain shield under a halo
            all.append((shieldPath(CGRect(x: 31, y: 2, width: 38, height: 54)), false))
            all.append((ring(CGRect(x: 33, y: 63, width: 34, height: 10), 4.2), false))
        case .figure:  // a small angel: halo, head, robe, wings behind
            wings(0.8, dy: -2)
            let robe = CGMutablePath()
            robe.move(to: CGPoint(x: 44, y: 46)); robe.addLine(to: CGPoint(x: 56, y: 46))
            robe.addLine(to: CGPoint(x: 63, y: 6)); robe.addLine(to: CGPoint(x: 37, y: 6)); robe.closeSubpath()
            all.append((robe.copy(strokingWithWidth: 3, lineCap: .round, lineJoin: .round, miterLimit: 4).union(robe), false))
            all.append((CGPath(ellipseIn: CGRect(x: 43, y: 49, width: 14, height: 14), transform: nil), false))
            all.append((ring(CGRect(x: 40, y: 67, width: 20, height: 7), 3.4), false))
        case .mitto, .mittoFilled:  // the app icon's creature: a picture traced from the icon, not paths (Wings.bitmap)
            break
        case .wing:  // one wing, large
            var fit = CGAffineTransform(translationX: 50, y: 40).scaledBy(x: 1.08, y: 1.08).translatedBy(x: -72, y: -43)
            all += wing(detail: detail).map { ($0.copy(using: &fit)!, false) }
        case .feather:  // one large feather
            let (f, cuts) = quill(base: CGPoint(x: 32, y: 10), angle: 55, length: 80, width: 24)
            all.append((f, false))
            all += cuts.map { ($0, true) }
        }
        return all
    }

    /// Draws into ctx, already scaled to unit space. Each shape is filled, then its outline cut by `gap` (unit space),
    /// so overlapping feathers read as separate; a cut shape is erased.
    static func draw(_ ctx: CGContext, detail: Int, style: Style = .wings, gap: CGFloat, fill: (CGContext, CGPath) -> Void) {
        for (s, cut) in shapes(detail: detail, style: style) {
            ctx.saveGState()
            ctx.setBlendMode(.clear)
            ctx.addPath(s)
            if cut { ctx.fillPath() } else { ctx.setLineWidth(gap * 2); ctx.strokePath() }
            ctx.restoreGState()
            if !cut { fill(ctx, s) }
        }
    }
}
