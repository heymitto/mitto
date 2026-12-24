// Pictures and words shared by the Mac's Settings and the iPhone's (Or 12-20: "when i'm changing something ... i should
// see how it'll look inside the settings and not guess"). Each is redrawn from the settings it shows.
import SwiftUI

/// Support's questions, answered in place (Or 12-20, after Vorssaint's Support: "texts we need to write, emails, q&a").
/// Plain facts about the app only; never a promise about the habit itself.
enum Questions {
    static let all: [(String, String)] = [
        ("Does it record me?", "No. The camera picture is read on this Mac, frame by frame, and never saved or sent anywhere. Only the times it caught you are kept."),
        ("It made a sound when I wasn’t doing anything", "Make that habit wait longer before it sounds: open it on Menu bar and pick a longer first time on its timing line."),
        ("It missed one", "Check that your face is in the light and that the right camera is picked in General. A shorter first time on the habit’s timing line catches quicker touches."),
        ("How do I stop it for a while?", "Open the menu and pick a pause: 15 min, 1 hour, Tomorrow, or ⋯ for other lengths and Until I resume. The camera is off while paused."),
        ("Do I need the iPhone app?", "Only for Phone, which notices when you pick up your iPhone. Mouth, Nose, Face and Posture work on the Mac alone."),
        ("Why can’t I turn on Posture?", "It needs to know how you sit first. Sit straight, then press Save posture under Posture on Menu bar."),
        ("How do I remove it?", "Hold Quit in the menu, then drag Mitto from Applications to the Trash."),
    ]
}

/// What's New, newest first, in the words of each day's work.
enum News {
    static let days: [(String, [String])] = [
        ("21 December", ["A new name: Mitto", "Glow around the whole screen, and any two cues together", "Write to us, or report a problem, from Support", "Help Mitto keep growing, if you like"]),
        ("20 December", ["Face: a hand on your cheeks, chin or forehead", "Fingers is now Mouth", "Posture: a save waits for you to sit still, and asks again when the camera or screen moves", "Choose how the icon looks while paused", "Pause until you resume", "The glow’s size",
                         "The menu’s copy on Menu bar, in words, and it stays put", "Answers to common questions in Support",
                         "System, Light or Dark, and six colours", "The notch cue in any of those colours",
                         "Settings in three groups: Essentials, App and Help", "Each habit opens in place on Menu bar",
                         "Every look is drawn as you change it", "Help on the iPhone too"]),
        ("19 December", ["The iPhone app: switches, pause and every setting",
                         "A switch reaches the Mac within a second", "The same buttons and choices on the Mac and the iPhone"]),
        ("18 December", ["A new name, My Guardian Angel, with wings in the menu bar", "Ten menu bar icons",
                         "A catch counts once, however long its sound plays"]),
    ]
}

/// Settings › Cue: the top of a Mac screen with the cue as it is set. Its shapes follow the real cue (Cue.swift): the
/// pill is the notch plus a wing each side, the habit's symbol in the cue colour, the line filling under it.
struct CuePicture: View {
    let parts: [String]  // up to two of pill | glow | edges | gray (GuardSettings.parts)
    let color: String?  // GuardSettings.cueColor
    let gray: Bool
    let dim: Double
    var glow: Double = 1
    @Environment(\.colorScheme) private var scheme
    static let notch = CGSize(width: 92, height: 15)

    var body: some View {
        let dark = scheme == .dark, n = CuePicture.notch, tint = CueColor.color(color, light: !dark)
        let grayed = parts.contains("gray")
        ZStack(alignment: .top) {
            desktop(dark)
                .grayscale(grayed && gray ? 1 : 0)
                .overlay(Color.black.opacity(grayed ? dim : 0))
            if parts.contains("edges") {  // the whole screen's edge (Or 12-21)
                Rectangle().strokeBorder(tint, lineWidth: 9 * glow).blur(radius: 6 * glow)
            }
            if parts.contains("glow") {
                UnevenRoundedRectangle(bottomLeadingRadius: 10, bottomTrailingRadius: 10)
                    .fill(tint)
                    .frame(width: n.width + 10 * glow, height: n.height + 6 * glow).blur(radius: 6 * glow).opacity(0.8)
            }
            if parts.contains("pill") {
                pill
            } else {
                UnevenRoundedRectangle(bottomLeadingRadius: 6, bottomTrailingRadius: 6).fill(Color.black)
                    .frame(width: n.width, height: n.height)
            }
        }
        .frame(maxWidth: .infinity).frame(height: 104)
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(Color.primary.opacity(0.1), lineWidth: 1))
        .animation(.snappy(duration: 0.25), value: "\(parts)\(color)\(gray)\(dim)\(glow)")
        .accessibilityHidden(true)
    }

    private var pill: some View {
        let w = CuePicture.notch.width + 70, c = CueColor.color(color)
        return ZStack(alignment: .topLeading) {
            UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9).fill(Color.black)
            Image(systemName: Habit.fingers.symbol).font(.system(size: 9, weight: .semibold)).foregroundStyle(c)
                .offset(x: 10, y: 4)
            Text(Habit.fingers.name).font(.system(size: 9, weight: .semibold)).foregroundStyle(.white)
                .frame(width: w - 10, alignment: .trailing).offset(y: 3)
            Capsule().fill(Color.white.opacity(0.16)).frame(width: w - 20, height: 1.5).offset(x: 10, y: 19)
            Capsule().fill(c).frame(width: (w - 20) * 0.6, height: 1.5).offset(x: 10, y: 19)
        }
        .frame(width: w, height: CuePicture.notch.height + 8)
    }

    /// A calm desktop: the menu bar, one window with an accent title, so gray and dim show on real colour.
    private func desktop(_ dark: Bool) -> some View {
        let ground = dark ? Color(white: 0.2) : Color(white: 0.9), win = dark ? Color(white: 0.28) : .white
        let line = dark ? Color(white: 0.4) : Color(white: 0.82)
        return ZStack(alignment: .top) {
            LinearGradient(colors: [Color.square.opacity(0.35), Color.square.opacity(0.1)], startPoint: .top, endPoint: .bottom)
                .background(ground)
            Rectangle().fill(.ultraThinMaterial).frame(height: CuePicture.notch.height)
            VStack(alignment: .leading, spacing: 7) {
                Capsule().fill(Color.square).frame(width: 60, height: 6)
                Capsule().fill(line).frame(width: 120, height: 5)
                Capsule().fill(line).frame(width: 90, height: 5)
            }
            .padding(12).frame(width: 190, height: 66, alignment: .topLeading)
            .background(win, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
            .offset(y: 30)
        }
    }
}
