// GuardSettings.pick (Shared/GuardSettings.swift): up to two cue parts, Or 12-21.
import XCTest

final class CuePartsTests: XCTestCase {
    func testOldFilesReadAsParts() {
        var s = GuardSettings()
        XCTAssertEqual(s.parts, ["pill"])
        s.cue = "glow"; s.alsoScreen = true
        XCTAssertEqual(s.parts, ["glow", "gray"])
        s.cue = "screen"
        XCTAssertEqual(s.parts, ["gray"])
    }

    func testTwoAtMostAndTheNotchPartsReplaceEachOther() {
        var s = GuardSettings()
        s.pick("edges", true); XCTAssertEqual(s.parts, ["pill", "edges"])
        s.pick("gray", true); XCTAssertEqual(s.parts, ["edges", "gray"])  // a third replaces the older
        s.pick("pill", true); s.pick("glow", true); XCTAssertEqual(s.parts, ["gray", "glow"])  // glow replaces the pill
        s.pick("gray", false); s.pick("glow", false); XCTAssertEqual(s.parts, ["glow"])  // the last one stays
    }

    /// Audit 12-23: a file edited by hand, or an older phone, can hold anything.
    func testAStrangeFileStillShowsACueInsideTheSliders() {
        var s = GuardSettings()
        s.cues = ["sparkle"]; XCTAssertEqual(s.parts, ["pill"])  // unknown names: the default, never no cue
        s.cues = ["glow", "glow", "pill", "edges", "gray"]; XCTAssertEqual(s.parts, ["glow", "edges"])
        s.cue = "nonsense"; s.cues = nil; XCTAssertEqual(s.parts, ["pill"])
        s.dim = 5; s.glow = 400; s.fitW = -9000; s.fitH = .infinity
        XCTAssertEqual([s.safeDim, s.safeGlow, s.safeFitW, s.safeFitH], [0.7, 1.8, -10, 10])
        s.dim = .nan; XCTAssertFalse(s.safeDim.isNaN)
    }

    /// Audit 12-23: nothing set for the login session reaches the process that holds the camera.
    func testTheGuardStartsWithAShortFixedEnvironment() {
        let e = cleanEnvironment(["HOME": "/Users/a", "PYTHONPATH": "/tmp/x", "DYLD_INSERT_LIBRARIES": "/tmp/y.dylib",
                                  "ZDOTDIR": "/tmp/z", "PATH": "/tmp/bin:/usr/bin", "LANG": "en_US.UTF-8"])
        XCTAssertEqual(e, ["HOME": "/Users/a", "LANG": "en_US.UTF-8", "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"])
    }

    func testAPickedColourRoundTrips() {
        XCTAssertEqual(CueColor.hex(CueColor.color("#3366CC")), "#3366CC")
        XCTAssertEqual(CueColor.rgb(nil).0, 1)  // orange by default
    }
}
