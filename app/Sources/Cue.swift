// The cue before the sound (board item 1, marked 12-13): a black pill that grows out of the notch, or a
// glow around it; on a screen with no notch the same pill drops from the top edge. Shapes and timings are
// the board's: wings +72 pt each side, an 8 pt lip under the notch, 0.24 s to open, the line fills in 3 s.
import SwiftUI

/// Settings › Cue › Color (Or 12-20); orange (#ff9f0a) by default.
var cueColor: Color { CueColor.color(Store.shared.settings.cueColor) }
/// Seconds from the cue to the first sound: the guard's CUE_WAIT, and Rules.PHONE_WAIT for the phone (it beeps
/// at once, Or 12-11). The line fills over this time; test_contracts.py keeps both sides equal.
let cueWait = 3.0, phoneWait = 0.0
func soundAfter(_ h: Habit) -> Double { Store.shared.wait(h) }  // each habit page has its own (12-16)

final class CueModel: ObservableObject {
    @Published var habit: Habit = .fingers
    @Published var open = false  // the black shape
    @Published var showContent = false  // icon, name, line: in after the shape, out before it
    @Published var sounding = false
    @Published var since = Date()
    @Published var wait: Double = 3  // seconds from the cue to the sound: the line fills over it
    @Published var faded = false  // Or 12-13: hand gone -> pill and line fade together, the line still moving
    @Published var notch: CGSize?  // nil: this screen has no notch
    @Published var cover: CGFloat = 0  // width of another app's black shape over the notch (Vorssaint), 0 = none
    @Published var reduceMotion = false
}

/// A borderless window may sit over the menu bar; macOS otherwise pushes it below.
final class CuePanel: NSPanel {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class CueController {
    static let shared = CueController()
    let model = CueModel()
    static let size = NSSize(width: 420, height: 60)
    private lazy var panel: CuePanel = {
        let p = CuePanel(contentRect: NSRect(origin: .zero, size: CueController.size),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.level = .screenSaver
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        p.contentView = NSHostingView(rootView: CueView(m: model))
        return p
    }()
    private lazy var edgePanel: CuePanel = {  // the screen-edge glow: a clear panel over the whole screen
        let p = CuePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.level = .screenSaver
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        p.contentView = NSHostingView(rootView: EdgeGlow(m: model))
        return p
    }()
    private var soundEnd: DispatchWorkItem?
    private var shown: [Habit: Date] = [:]  // habits whose cue is open now, with their start
    private var run = 0  // raised by every on(): Try it's timers act only while theirs is the latest

    /// Settings › Cue › Show the cue on: the screen with the active window (NSScreen.main), the mouse, or the main one.
    private(set) var screen: NSScreen?
    static func chosenScreen() -> NSScreen? {
        switch Store.shared.settings.cueScreen {
        case "mouse": return NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        case "main": return NSScreen.screens.first
        default: return NSScreen.main ?? NSScreen.screens.first
        }
    }

    /// Puts the panel at the top centre of the chosen screen and measures its notch.
    private func place(measureCover: Bool = true) {
        guard let screen = Self.chosenScreen() else { return }
        self.screen = screen
        if screen.safeAreaInsets.top > 0, let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            let fit = Store.shared.settings  // Settings › Notch fit: points added to the measured notch (Vorssaint's idea)
            model.notch = CGSize(width: screen.frame.width - l.width - r.width + fit.safeFitW,
                                 height: screen.safeAreaInsets.top + fit.safeFitH)
        } else {
            model.notch = nil
        }
        model.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        // Or 12-21: another app's black over the notch, so the glow goes around it
        if measureCover, let n = model.notch, !Set(Store.shared.settings.parts).isDisjoint(with: ["glow", "edges"]) { model.cover = Self.cover(screen, notch: n) }
        let s = CueController.size
        let frame = NSRect(x: screen.frame.midX - s.width / 2, y: screen.frame.maxY - s.height, width: s.width, height: s.height)
        if panel.frame != frame { panel.setFrame(frame, display: false) }
        if !panel.isVisible { panel.orderFrontRegardless() }
        if Store.shared.settings.parts.contains("edges") {  // Or 12-21: the whole screen's edge glows
            if edgePanel.frame != screen.frame { edgePanel.setFrame(screen.frame, display: false) }
            if !edgePanel.isVisible { edgePanel.orderFrontRegardless() }
        } else if edgePanel.isVisible { edgePanel.orderOut(nil) }
    }

    func on(_ h: Habit, wait: Double? = nil) {
        run += 1
        model.wait = wait ?? soundAfter(h)
        place()
        shown[h] = Date()
        show(h, since: shown[h]!)
        withAnimation(.easeOut(duration: 0.24)) { model.open = true }
        withAnimation(.easeOut(duration: 0.15).delay(0.12)) { model.showContent = true }
        if Store.shared.screenCue { grayLater(seconds: max(model.wait - 1, 1.2)) }  // full by the sound
    }

    /// Gray starts only once the hand has stayed 1 s, so a quick touch never flashes the screen (Or 12-15).
    private var grayWait: DispatchWorkItem?
    private func grayLater(seconds: Double) {
        grayWait?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self, self.model.open, !self.model.faded else { return }
            Gray.shared.set(true, seconds: seconds)
        }
        grayWait = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: w)
    }

    private func show(_ h: Habit, since: Date) {
        model.habit = h
        model.sounding = false
        model.since = since
        model.faded = false
    }

    /// Closes h's cue; another habit still open keeps the pill and shows its own line where it really is.
    func off(_ h: Habit) {
        shown[h] = nil
        guard model.habit == h, model.open else { return }
        if let (next, since) = shown.max(by: { $0.value < $1.value }) {
            model.wait = soundAfter(next)
            withAnimation(.easeOut(duration: 0.15)) { show(next, since: since) }
            return
        }
        close()
    }

    /// The guard stopped: no "off" will come.
    func closeAll() {
        shown = [:]
        if model.open { close() }
    }

    private func close() {
        withAnimation(.easeIn(duration: 0.15)) {
            model.showContent = false
            model.sounding = false
        }
        withAnimation(.easeIn(duration: 0.24).delay(0.1)) { model.open = false }
        grayWait?.cancel()
        Gray.shared.set(false)
    }

    /// The guard lost the hand (hold: the cue fades out) or sees it again (run: it fades back in).
    func line(_ h: Habit, running: Bool) {
        guard model.open, model.habit == h else { return }
        withAnimation(running ? .easeOut(duration: 0.15) : .easeIn(duration: 0.3)) { model.faded = !running }
        if !running { grayWait?.cancel(); Gray.shared.set(false) }  // colour back with the hand gone
        else if Store.shared.screenCue { grayLater(seconds: 0.6) }  // the hand is back: so is the cue, after the same 1 s
    }

    /// The sound icon replaces the habit's for 0.85 s while the sound plays.
    func sound(_ h: Habit) {
        guard model.open, model.habit == h else { return }
        model.sounding = true
        if Store.shared.settings.parts.contains("gray") && !Store.shared.screenCue { Gray.shared.set(true) }  // another part + gray and dim: from the sound (Or 12-15)
        soundEnd?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.model.sounding = false }
        soundEnd = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.85, execute: w)
    }

    /// Settings › a slider or colour: the cue shows while it moves, then closes; no sound, no gray. Already open
    /// (a demo or the last tick), it only redraws: reading the other apps' windows on every tick made sliders stutter (Or 12-21).
    private var peekEnd: DispatchWorkItem?
    func peek() {
        if model.open && shown.isEmpty { place(measureCover: false) } else { on(.fingers); shown[.fingers] = nil }
        peekEnd?.cancel()
        let r = run
        let w = DispatchWorkItem { [weak self] in
            guard let self, self.run == r, self.shown.isEmpty else { return }
            self.close()
        }
        peekEnd = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: w)
    }

    /// Settings › Sound & cue › Try it: one whole cycle with the sound.
    /// A second press, or a real cue, starts a new run and cancels this one's timers. "Cue only": no sound.
    func tryIt(_ h: Habit, sound path: String) {
        // Or 12-21: "waits too long, ends too fast", then "too long": sounds after 1 s, closes 1.5 s later
        let wait = 1.0
        on(h, wait: wait)
        shown[h] = nil  // a demo: a real cue's off must not wait for it
        let r = run
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
            guard self.run == r else { return }
            if Store.shared.mix(h) != "cue" { Store.play(path) }
            self.sound(h)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + wait + 1.5) {
            guard self.run == r, self.shown.isEmpty, self.model.habit == h else { return }
            self.close()
        }
    }

    /// The widest window of another app lying over the notch (Vorssaint's island), so the glow goes around it.
    /// Window frames need no permission; only names and pixels do.
    static func cover(_ screen: NSScreen, notch n: CGSize) -> CGFloat {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let me = ProcessInfo.processInfo.processIdentifier
        let mid = screen.frame.midX  // window bounds are in top-left global points; the main screen starts at 0
        let widths = list.compactMap { w -> CGFloat? in
            guard (w[kCGWindowOwnerPID as String] as? Int32) != me,
                  let d = w[kCGWindowBounds as String] as? NSDictionary,
                  let b = CGRect(dictionaryRepresentation: d),
                  b.minY <= 0, b.height <= n.height + 8, b.minX < mid, b.maxX > mid, b.width < 600 else { return nil }
            return b.width
        }
        return widths.max() ?? 0
    }
}

/// Takes the colour out of the cue's screen and/or dims it (Settings), gradually, from the first sound until the hand leaves.
/// A click-through window per screen under the cue; its backdrop greys whatever lies behind it and a black layer
/// over it dims it (no permission).
/// shortcut: CABackdropLayer and CAFilter are private classes; if a macOS update drops them, nothing greys.
final class Gray {
    static let shared = Gray()
    private var windows: [NSWindow] = []
    private var layers: [CALayer] = []
    private var dims: [CALayer] = []
    private var on = false
    private var hide: DispatchWorkItem?
    private let key = "filters.sat.inputAmount"

    func set(_ gray: Bool, seconds: Double = 1.2) {
        guard gray != on else { return }
        on = gray
        hide?.cancel()
        if gray {
            if windows.isEmpty { build() }
            windows.forEach { $0.orderFrontRegardless() }
            fade(gray: Store.shared.gray, dim: Store.shared.dim, seconds: seconds)
        } else {
            fade(gray: false, dim: 0, seconds: 0.4)
            let w = DispatchWorkItem { [weak self] in
                self?.windows.forEach { $0.close() }
                self?.windows = []; self?.layers = []; self?.dims = []
            }
            hide = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: w)
        }
    }

    private func build() {
        guard let backdrop = NSClassFromString("CABackdropLayer") as? CALayer.Type,
              let filter = NSClassFromString("CAFilter") as? NSObject.Type else { return }
        for screen in [CueController.shared.screen ?? NSScreen.main].compactMap({ $0 }) {  // the cue's screen only (12-16)
            let w = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue - 1)  // under the cue
            w.ignoresMouseEvents = true
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = false
            w.animationBehavior = .none  // the default close animation blurs the whole screen for ~0.2 s
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            let host = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
            host.wantsLayer = true
            w.contentView = host
            let l = backdrop.init()
            l.frame = host.bounds
            l.setValue(true, forKey: "windowServerAware")
            guard let sat = filter.perform(NSSelectorFromString("filterWithType:"), with: "colorSaturate")?
                .takeUnretainedValue() as? NSObject else { return }
            sat.setValue("sat", forKey: "name")
            sat.setValue(1.0, forKey: "inputAmount")
            l.filters = [sat]
            host.layer?.addSublayer(l)
            let d = CALayer()
            d.frame = host.bounds
            d.backgroundColor = NSColor.black.cgColor
            d.opacity = 0
            host.layer?.addSublayer(d)
            windows.append(w)
            layers.append(l)
            dims.append(d)
        }
    }

    /// Settings › How dark: the screen grays and dims at the slider's value while it moves, then comes back (Or 12-21).
    private var previewEnd: DispatchWorkItem?
    func preview() {
        if on { fade(gray: true, dim: Store.shared.dim, seconds: 0.15) } else { set(true, seconds: 0.25) }
        previewEnd?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.set(false) }
        previewEnd = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: w)
    }

    private func fade(gray: Bool, dim: Double, seconds: Double) {
        let amount = gray ? 0.0 : 1.0
        for d in dims {
            let from = d.presentation()?.opacity ?? d.opacity
            d.opacity = Float(dim)
            let a = CABasicAnimation(keyPath: "opacity")
            a.fromValue = from
            a.toValue = Float(dim)
            a.duration = seconds
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            d.add(a, forKey: "dim")
        }
        for l in layers {
            let from = (l.presentation()?.value(forKeyPath: key) as? Double) ?? (l.value(forKeyPath: key) as? Double) ?? 1
            l.setValue(amount, forKeyPath: key)
            let a = CABasicAnimation(keyPath: key)
            a.fromValue = from
            a.toValue = amount
            a.duration = seconds
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            l.add(a, forKey: "gray")
        }
    }
}

struct CueView: View {
    @ObservedObject var m: CueModel
    @ObservedObject var store = Store.shared
    @Environment(\.colorScheme) var scheme

    var body: some View {
        Group {
            let parts = store.settings.parts
            if !parts.contains("pill") && !parts.contains("glow") {
                Color.clear  // the screen's edge or gray and dim is the cue (EdgeGlow, Gray)
            } else if let n = m.notch {
                if parts.contains("glow") { glow(n) } else { notchPill(n) }
            } else {
                edgePill
            }
        }
        .frame(width: CueController.size.width, height: CueController.size.height, alignment: .top)
        .opacity(m.faded ? 0 : 1)
    }

    // Grows out of the notch. Closed it hides inside the notch (a little smaller, so no corner shows).
    func notchPill(_ n: CGSize) -> some View {
        let wide = n.width + 144
        let open = m.open || m.reduceMotion
        // The content keeps its place and is cut by the growing shape, so nothing shows outside the black.
        return ZStack(alignment: .top) {
            Color.black
            content(width: wide, top: 7, barTop: n.height + 2, barInset: 14)
                .frame(width: wide)
                .opacity(m.showContent ? 1 : 0)
        }
        .frame(width: open ? wide + 12 : n.width - 14, height: open ? n.height + 8 : n.height - 4, alignment: .top)  // + the two outward curves
        .clipShape(NotchShape(top: open ? 6 : 3, bottom: open ? 14 : 8))
        .opacity(m.reduceMotion ? (m.open ? 1 : 0) : 1)
    }

    // No notch: the same pill drops from the top edge, attached to it.
    var edgePill: some View {
        ZStack(alignment: .top) {
            UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12)
                .fill(Color.black)
                .frame(width: 200, height: 36)
            content(width: 200, top: 7, barTop: 29, barInset: 12)
                .opacity(m.showContent || m.reduceMotion ? 1 : 0)
        }
        .offset(y: m.open || m.reduceMotion ? 0 : -36)
        .opacity(m.reduceMotion ? (m.open ? 1 : 0) : 1)
    }

    // Warm light around the notch; brighter while the sound plays. The notch itself has no pixels.
    func glow(_ n: CGSize) -> some View {
        let warm = CueColor.color(Store.shared.settings.cueColor, light: scheme != .dark)
        let w = m.cover > n.width ? m.cover - 12 + store.settings.safeFitW : n.width  // Vorssaint's window = its black + a 6 pt outward curve each side
        let k = store.settings.safeGlow  // Settings › Cue › Glow size
        return UnevenRoundedRectangle(bottomLeadingRadius: 14 * k, bottomTrailingRadius: 14 * k)
            .fill(warm)
            .frame(width: w + 14 * k, height: n.height + 7 * k)
            .blur(radius: (m.sounding ? 11 : 9) * k)
            .opacity(m.open ? (m.sounding ? 0.9 : 0.6) : 0)
            .animation(.easeOut(duration: 0.15), value: m.sounding)
            .frame(width: CueController.size.width, height: CueController.size.height, alignment: .top)
            .mask {  // light only outside the black: never tints the notch or another app's shape over it
                ZStack(alignment: .top) {
                    Rectangle()
                    UnevenRoundedRectangle(bottomLeadingRadius: 8, bottomTrailingRadius: 8)
                        .frame(width: w, height: n.height).blendMode(.destinationOut)
                }
                .compositingGroup()
            }
    }

    func content(width: CGFloat, top: CGFloat, barTop: CGFloat, barInset: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Image(systemName: m.sounding ? "speaker.wave.2.fill" : m.habit.symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(cueColor)
                .frame(width: 18, height: 18)
                .offset(x: 16, y: top)
            Text(m.habit.name)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: width - 14, height: 18, alignment: .trailing)
                .offset(y: top)
            TimelineView(.animation(minimumInterval: 1 / 60, paused: !m.open)) { _ in
                let wait = m.wait  // Date(), not ctx.date: ctx.date is far off before the first tick
                let p = wait <= 0 ? 1 : min(1, max(0, Date().timeIntervalSince(m.since) / wait))
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.16))
                    Capsule().fill(cueColor).frame(width: (width - 2 * barInset) * p)
                }
                .frame(width: width - 2 * barInset, height: 2)
            }
            .offset(x: barInset, y: barTop)
        }
        .frame(width: width, height: barTop + 2, alignment: .topLeading)
    }
}

/// The whole screen's edge glows in the cue colour, brighter while it sounds (Or 12-21); the glow size scales it.
struct EdgeGlow: View {
    @ObservedObject var m: CueModel
    @ObservedObject var store = Store.shared

    var body: some View {
        let k = store.settings.safeGlow
        ZStack(alignment: .top) {
            Rectangle().strokeBorder(cueColor, lineWidth: 14 * k)
            if let n = m.notch {  // Or 12-21: the top edge goes around the notch, or another app's black over it, never behind it
                let w = m.cover > n.width ? m.cover - 12 + store.settings.safeFitW : n.width
                UnevenRoundedRectangle(bottomLeadingRadius: 14 * k, bottomTrailingRadius: 14 * k).fill(cueColor)
                    .frame(width: w + 14 * k, height: n.height + 7 * k)
                    .mask {
                        ZStack(alignment: .top) {
                            Rectangle()
                            UnevenRoundedRectangle(bottomLeadingRadius: 8, bottomTrailingRadius: 8)
                                .frame(width: w, height: n.height).blendMode(.destinationOut)
                        }
                        .compositingGroup()
                    }
            }
        }
        .blur(radius: (m.sounding ? 18 : 14) * k)
        .opacity(m.open && !m.faded ? (m.sounding ? 0.95 : 0.7) : 0)
        .animation(.easeOut(duration: 0.15), value: m.sounding)
        .ignoresSafeArea()
    }
}

/// The notch's own outline: the top corners curve outward into the screen edge (so the black grows out of
/// the bezel with no corner showing) and the bottom corners round in. Or 12-13: "fit it to the notch properly".
struct NotchShape: Shape {
    var top: CGFloat
    var bottom: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(top, bottom) }
        set { top = newValue.first; bottom = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + top, y: r.minY + top), control: CGPoint(x: r.minX + top, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + top, y: r.maxY - bottom))
        p.addQuadCurve(to: CGPoint(x: r.minX + top + bottom, y: r.maxY), control: CGPoint(x: r.minX + top, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - top - bottom, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - top, y: r.maxY - bottom), control: CGPoint(x: r.maxX - top, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - top, y: r.minY + top))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - top, y: r.minY))
        p.closeSubpath()
        return p
    }
}
