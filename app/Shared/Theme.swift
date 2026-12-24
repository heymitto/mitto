// The one palette of both apps (DESIGN.md §3). Every accent comes from here.
import SwiftUI
#if os(macOS)
import AppKit
private func dynamic(_ l: (CGFloat, CGFloat, CGFloat), _ d: (CGFloat, CGFloat, CGFloat)) -> Color {
    Color(nsColor: NSColor(name: nil) { a in
        let c = a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? d : l
        return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1) })
}
#else
import UIKit
private func dynamic(_ l: (CGFloat, CGFloat, CGFloat), _ d: (CGFloat, CGFloat, CGFloat)) -> Color {
    Color(UIColor { t in let c = t.userInterfaceStyle == .dark ? d : l; return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1) })
}
#endif

/// Settings › Appearance (Or 12-20 "colors inside (not just purple), add 5 more"). Violet is the app icon's.
/// `base` fills squares and buttons under white text; `dark` is the lighter text colour on black.
enum Accent: String, CaseIterable, Identifiable {
    case violet, blue, teal, green, orange, pink
    var id: String { rawValue }
    var name: String { rawValue.capitalized }
    var base: (CGFloat, CGFloat, CGFloat) {
        switch self {
        case .violet: (0.36, 0.28, 0.78)
        case .blue: (0.0, 0.4, 0.85)
        case .teal: (0.0, 0.47, 0.52)
        case .green: (0.13, 0.5, 0.24)
        case .orange: (0.72, 0.3, 0.0)
        case .pink: (0.78, 0.17, 0.44)
        }
    }
    var dark: (CGFloat, CGFloat, CGFloat) {
        switch self {
        case .violet: (0.66, 0.6, 0.95)
        case .blue: (0.42, 0.66, 1.0)
        case .teal: (0.35, 0.8, 0.82)
        case .green: (0.45, 0.82, 0.53)
        case .orange: (1.0, 0.64, 0.3)
        case .pink: (1.0, 0.56, 0.72)
        }
    }
    /// The chosen one; each app sets it from settings.json (accent) and redraws.
    static var now = Accent.violet
    /// System | Light | Dark, by settings.json `theme` (nil = system).
    static let themes = [("system", "System"), ("light", "Light"), ("dark", "Dark")]
}

extension Accent {
    static func rgb(_ c: (CGFloat, CGFloat, CGFloat)) -> Color { Color(red: c.0, green: c.1, blue: c.2) }
    static var swatches: [(Accent, Color, String)] { allCases.map { ($0, rgb($0.base), $0.name) } }
    /// The notch cue (Or 12-20 "the color from the notch or progress bar ... modify as well"): bright on the black
    /// notch; orange, the default, is the cue's old amber. `cueLight` is the glow over a light menu bar.
    var cue: (CGFloat, CGFloat, CGFloat) { self == .orange ? (1, 0.62, 0.04) : dark }
    var cueLight: (CGFloat, CGFloat, CGFloat) { self == .orange ? (0.91, 0.47, 0) : base }
    static var cueSwatches: [(Accent, Color, String)] { allCases.map { ($0, rgb($0.cue), $0.name) } }
}

private func blend(_ a: (CGFloat, CGFloat, CGFloat), _ to: CGFloat, _ t: CGFloat) -> (CGFloat, CGFloat, CGFloat) {
    (a.0 + (to - a.0) * t, a.1 + (to - a.1) * t, a.2 + (to - a.2) * t)
}

extension Color {
    /// The accent, lighter in dark mode so it reads on black.
    static var angel: Color { dynamic(Accent.now.base, Accent.now.dark) }
    /// One step per habit for the bar of today's catches: dark to light, light to dark in dark mode.
    static func ramp(_ h: Habit) -> Color {
        let i = Habit.allCases.firstIndex(of: h)!, b = Accent.now.base, d = Accent.now.dark
        let light = [blend(b, 0, 0.35), b, blend(b, 1, 0.35), blend(b, 1, 0.65)]
        let dark = [blend(d, 1, 0.3), d, b, blend(b, 0, 0.15)]
        return dynamic(light[i], dark[i])
    }
    /// The icon squares and filled buttons: one shade in both modes, deep enough for a white symbol.
    static var square: Color { let b = Accent.now.base; return Color(red: b.0, green: b.1, blue: b.2) }
}

// MARK: the shared controls (DESIGN.md §9): both apps draw their buttons and choices from here, so they stay alike.

/// A violet capsule. `prominent` is the one main action of a screen (filled, white label); the rest are tinted.
/// The fill is `square`, not `angel`: white on the dark-mode `angel` would read at 2:1.
struct AngelButton: ButtonStyle {
    var prominent = false
    @Environment(\.isEnabled) private var enabled
    #if os(macOS)
    private let pad = EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12)
    #else
    private let pad = EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20)
    #endif
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .font(.body.weight(.semibold)).lineLimit(1)
            .padding(pad)
            .foregroundStyle(prominent ? Color.white : Color.angel)
            .background(Capsule().fill(prominent ? Color.square : Color.angel.opacity(0.14)))
            .contentShape(Capsule())
            .opacity(!enabled ? 0.4 : c.isPressed ? 0.7 : 1)
    }
}
extension ButtonStyle where Self == AngelButton {
    static var angel: AngelButton { AngelButton() }
    static var angelProminent: AngelButton { AngelButton(prominent: true) }
}

/// A choice of a few short values in one row (0.5 s | 1 s | 2 s). The chosen one differs twice: violet fill, white text.
struct Segments<T: Hashable>: View {
    @Binding var value: T
    let options: [(T, String)]
    @Namespace private var pill
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { i in
                let on = options[i].0 == value
                Button { withAnimation(still ? nil : .snappy(duration: 0.25)) { value = options[i].0 } } label: {
                    Text(options[i].1).font(.body.weight(.medium)).lineLimit(1).fixedSize()
                        .padding(.horizontal, 10).padding(.vertical, Segments.vpad).frame(minWidth: 40)
                        .foregroundStyle(on ? Color.white : Color.primary)
                        .background { if on { Capsule().fill(Color.square).matchedGeometryEffect(id: "pill", in: pill) } }  // the fill slides to the new choice
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Capsule().fill(Color.primary.opacity(0.07)))
        .fixedSize()
    }
    #if os(macOS)
    static var vpad: CGFloat { 3 }
    #else
    static var vpad: CGFloat { 8 }  // a finger: each choice about 40 pt tall
    #endif
}

/// A colour choice: one dot per colour, the chosen one ticked and ringed (the accent and the notch cue, both apps).
/// The cue's colour: a swatch's name, or "#RRGGBB" from the colour picker (Or 12-21 "color picker from the rgb"); nil = orange.
enum CueColor {
    static func rgb(_ s: String?, light: Bool = false) -> (CGFloat, CGFloat, CGFloat) {
        if let s, s.hasPrefix("#"), s.count == 7, let v = UInt32(s.dropFirst(), radix: 16) {
            return (CGFloat(v >> 16 & 255) / 255, CGFloat(v >> 8 & 255) / 255, CGFloat(v & 255) / 255)
        }
        let a = Accent(rawValue: s ?? "") ?? .orange
        return light ? a.cueLight : a.cue
    }
    static func color(_ s: String?, light: Bool = false) -> Color { Accent.rgb(rgb(s, light: light)) }
    /// A picked colour as "#RRGGBB" (sRGB).
    static func hex(_ c: Color) -> String {
        #if os(macOS)
        let n = NSColor(c).usingColorSpace(.sRGB) ?? .orange
        let (r, g, b) = (n.redComponent, n.greenComponent, n.blueComponent)
        #else
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(c).getRed(&r, green: &g, blue: &b, alpha: &a)
        #endif
        let i = { (v: CGFloat) in Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", i(r), i(g), i(b))
    }
    /// The swatches by name, for Swatches with the setting's own string.
    static var swatches: [(String, Color, String)] { Accent.cueSwatches.map { ($0.0.rawValue, $0.1, $0.2) } }
}

struct Swatches<T: Hashable>: View {
    @Binding var value: T
    let options: [(T, Color, String)]
    var body: some View {
        HStack(spacing: Swatches.gap) {
            ForEach(options.indices, id: \.self) { i in
                let (a, c, name) = options[i], on = a == value
                Button { withAnimation(.snappy(duration: 0.2)) { value = a } } label: {
                    Circle().fill(c).frame(width: Swatches.size, height: Swatches.size)
                        .overlay { if on { Image(systemName: "checkmark").font(.system(size: Swatches.size * 0.45, weight: .bold)).foregroundStyle(.white) } }
                        .padding(Swatches.ring)
                        .overlay(Circle().strokeBorder(on ? c : Color.clear, lineWidth: 2))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .fixedSize()
    }
    #if os(macOS)
    static var size: CGFloat { 16 }
    static var ring: CGFloat { 3 }
    static var gap: CGFloat { 2 }
    #else
    static var size: CGFloat { 28 }  // a finger: 36 pt each
    static var ring: CGFloat { 4 }
    static var gap: CGFloat { 6 }
    #endif
}

// MARK: Appearance, both apps

/// A small window in the mode it stands for, its sidebar's chosen row in the accent; System is half light, half dark.
struct ThemePicture: View {
    let mode: String, chosen: Bool
    var body: some View {
        ZStack {
            if mode == "system" {
                window(dark: false)
                window(dark: true).mask(Diagonal())
            } else {
                window(dark: mode == "dark")
            }
        }
        .frame(width: ThemePicture.size.width, height: ThemePicture.size.height)
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(chosen ? Color.angel : Color.primary.opacity(0.15), lineWidth: chosen ? 2.5 : 1))
    }

    #if os(macOS)
    static let size = CGSize(width: 132, height: 82)
    #else
    static let size = CGSize(width: 100, height: 66)
    #endif

    func window(dark: Bool) -> some View {
        let page = dark ? Color(white: 0.16) : Color.white, bar = dark ? Color(white: 0.24) : Color(white: 0.92)
        let side = dark ? Color(white: 0.2) : Color(white: 0.95), line = dark ? Color(white: 0.38) : Color(white: 0.8)
        return VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach([Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.18), Color(red: 0.16, green: 0.79, blue: 0.25)], id: \.self) {
                    Circle().fill($0).frame(width: 6, height: 6)
                }
                Spacer()
            }
            .padding(.horizontal, 8).frame(height: 16).background(bar)
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 5) {
                    Capsule().fill(Color.square).frame(width: 26, height: 5)
                    Capsule().fill(line).frame(width: 20, height: 4)
                    Capsule().fill(line).frame(width: 23, height: 4)
                }
                .padding(7).frame(width: 40, alignment: .leading).frame(maxHeight: .infinity, alignment: .top).background(side)
                VStack(alignment: .leading, spacing: 6) {
                    Capsule().fill(line).frame(width: 56, height: 5)
                    Capsule().fill(line).frame(width: 42, height: 5)
                    Capsule().fill(line).frame(width: 50, height: 5)
                }
                .padding(9)
                Spacer(minLength: 0)
            }
            .background(page)
        }
    }
}

/// The lower-right half of a rectangle: the dark side of System.
struct Diagonal: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in p.move(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.closeSubpath() }
    }
}

extension Font {
    /// A section's name above its group: title case, never capitals (the iPhone's Form headers are the same idiom).
    #if os(macOS)
    static let sectionTitle = Font.system(size: 13, weight: .semibold)
    #else
    static let sectionTitle = Font.subheadline.weight(.semibold)
    #endif
}
