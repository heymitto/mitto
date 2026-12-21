// The three drawings from the exact board (Or 12-16 "go with your picks on the exact board"): the timing of a
// habit as one line, "How close" as rings around the nose, "How much slouch" as a head that drops.
// Each only shows; the controls stay as plain rows next to or under it.
import SwiftUI

/// What starts a run, then each step after it. Not to scale: every step gets the same room, its time written under it.
struct TimingPicture: View {
    /// A time on the line that is also its setting (audit 6): click it, pick another.
    struct Choice { let options: [(Double, String)]; let value: Double; let set: (Double) -> Void }
    struct Step { let label: String, after: String, hot: Bool; var choice: Choice? = nil }  // hot: a sound, drawn in the accent violet
    let start: String
    let steps: [Step]
    let look: Look

    var body: some View {
        GeometryReader { g in
            let edge: CGFloat = 40, n = CGFloat(steps.count)
            let x = { (i: Int) in edge + (g.size.width - 2 * edge) * CGFloat(i) / n }
            ZStack {
                ForEach(steps.indices, id: \.self) { i in
                    Path { p in p.move(to: CGPoint(x: x(i), y: 28)); p.addLine(to: CGPoint(x: x(i + 1), y: 28)) }
                        .stroke(steps[i].hot ? Color.angel : look.grey.opacity(0.6), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    time(steps[i]).position(x: (x(i) + x(i + 1)) / 2, y: 46)
                }
                ForEach(0...steps.count, id: \.self) { i in
                    let hot = i > 0 && steps[i - 1].hot
                    Circle().fill(hot ? Color.angel : Color(nsColor: .windowBackgroundColor))
                        .overlay(Circle().strokeBorder(hot ? Color.angel : look.grey, lineWidth: 1.5))
                        .frame(width: 11, height: 11).position(x: x(i), y: 28)
                    Text(i == 0 ? start : steps[i - 1].label).font(.system(size: 11, weight: .medium)).fixedSize()
                        .position(x: x(i), y: 9)
                }
            }
        }
        .frame(height: 58)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder func time(_ s: Step) -> some View {
        if let c = s.choice {
            Menu {
                ForEach(c.options, id: \.0) { o in Button(o.1) { c.set(o.0) } }
            } label: {
                HStack(spacing: 3) {
                    Text(s.after)
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                }
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.angel)
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(Capsule().fill(Color.angel.opacity(0.14)))
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("\(s.label) after \(s.after)")
        } else {
            Text(s.after).font(.system(size: 12)).foregroundStyle(Color.primary.opacity(0.72)).fixedSize()  // card 7A
        }
    }
}

/// A nose from the front with three rings around a nostril: Touching, Close, Near. The chosen one is violet.
struct NoseRings: View {
    let near: Double
    let look: Look

    var body: some View {
        Canvas { c, size in
            c.scaleBy(x: size.width / 120, y: size.height / 84)
            let P = { (x: CGFloat, y: CGFloat) in CGPoint(x: x, y: y) }
            var nose = Path()
            nose.move(to: P(52, 4)); nose.addCurve(to: P(40, 48), control1: P(52, 24), control2: P(46, 38))
            nose.addCurve(to: P(46, 64), control1: P(35, 56), control2: P(38, 64))
            nose.move(to: P(68, 4)); nose.addCurve(to: P(80, 48), control1: P(68, 24), control2: P(74, 38))
            nose.addCurve(to: P(74, 64), control1: P(85, 56), control2: P(82, 64))
            nose.move(to: P(46, 64)); nose.addCurve(to: P(56, 64), control1: P(50, 68), control2: P(54, 66))
            nose.move(to: P(74, 64)); nose.addCurve(to: P(64, 64), control1: P(70, 68), control2: P(66, 66))
            nose.move(to: P(56, 64)); nose.addCurve(to: P(64, 64), control1: P(58, 66), control2: P(62, 66))
            c.stroke(nose, with: .color(look.grey), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            for cx in [50.0, 70.0] { c.fill(Path(ellipseIn: CGRect(x: cx - 3.5, y: 58, width: 7, height: 4)), with: .color(look.grey)) }
            for (r, v) in [(8.0, 0.06), (15.0, 0.10), (22.0, 0.14)] {  // the guard's three steps (STEPS["near"])
                let on = abs(v - near) < 0.01
                c.stroke(Path(ellipseIn: CGRect(x: 50 - r, y: 60 - r, width: 2 * r, height: 2 * r)),
                         with: .color(on ? Color.angel : look.grey.opacity(0.35)), lineWidth: on ? 2 : 1)
            }
        }
        .frame(width: 90, height: 63)
        .accessibilityHidden(true)  // the segmented choice next to it says the same
    }
}

/// Your saved posture as a dashed head, and the head dropped by the chosen amount: Small, Medium, Big.
struct SlouchDrop: View {
    let drop: Double
    let look: Look

    var body: some View {
        Canvas { c, _ in
            let levels: [(Double, CGFloat)] = [(0.15, 12), (0.25, 22), (0.35, 32)]  // the guard's steps (STEPS["drop"])
            let y = levels.first { abs($0.0 - drop) < 0.01 }?.1 ?? 22
            let head = { (dy: CGFloat) in Path(ellipseIn: CGRect(x: 26, y: 6 + dy, width: 18, height: 18)) }
            c.stroke(head(0), with: .color(look.grey), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            c.stroke(head(y), with: .color(Color.angel), lineWidth: 1.5)
            var body = Path()
            body.move(to: CGPoint(x: 35, y: 24 + y)); body.addLine(to: CGPoint(x: 35, y: 68))
            c.stroke(body, with: .color(look.grey), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            for (_, dy) in levels {
                var tick = Path()
                tick.move(to: CGPoint(x: 64, y: 15 + dy)); tick.addLine(to: CGPoint(x: 82, y: 15 + dy))
                c.stroke(tick, with: .color(dy == y ? Color.angel : look.grey.opacity(0.4)), lineWidth: dy == y ? 2 : 1)
            }
            var saved = Path()
            saved.move(to: CGPoint(x: 64, y: 15)); saved.addLine(to: CGPoint(x: 82, y: 15))
            c.stroke(saved, with: .color(look.grey), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
        }
        .frame(width: 90, height: 63)
        .accessibilityHidden(true)
    }
}
