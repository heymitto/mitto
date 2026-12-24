// GuardSettings.merge (Shared/Merge.swift): a change made on each side in the same 5 s both stay.
import XCTest

final class MergeTests: XCTestCase {
    func testBothSidesKeepTheirChange() {
        let base = GuardSettings()
        var mac = base, phone = base
        mac.habits["nose"] = false; mac.camera = "Desk"
        phone.habits["phone"] = false; phone.sounds["fingers"] = "/x.aiff"; phone.camera = "Old"
        let out = GuardSettings.merge(base: base, phone: phone, mac: mac)
        XCTAssertEqual(out.habits["nose"], false)  // the Mac's change stays
        XCTAssertEqual(out.habits["phone"], false)  // the phone's change arrives
        XCTAssertEqual(out.sounds["fingers"], "/x.aiff")
        XCTAssertEqual(out.camera, "Desk")  // Mac-only keys never come from the phone
    }

    func testNoBaseTakesThePhoneWhole() {
        var mac = GuardSettings(), phone = GuardSettings()
        mac.habits["nose"] = false; phone.mix = "cue"
        let out = GuardSettings.merge(base: nil, phone: phone, mac: mac)
        XCTAssertEqual(out.habits["nose"], true)
        XCTAssertEqual(out.mix, "cue")
    }

    /// Audit 12-23: a file edited by hand, or an older phone, can hold anything.
    func testNumbersFromAFileStayInsideTheSliders() {
        var s = GuardSettings()
        s.dim = 5; s.glow = 400; s.fitW = -9000; s.fitH = .infinity
        XCTAssertEqual([s.safeDim, s.safeGlow, s.safeFitW, s.safeFitH], [0.7, 1.8, -10, 10])
    }

    /// Audit 12-23: nothing set for the login session reaches the process that holds the camera.
    func testTheGuardStartsWithAShortFixedEnvironment() {
        let e = cleanEnvironment(["HOME": "/Users/a", "PYTHONPATH": "/tmp/x", "DYLD_INSERT_LIBRARIES": "/tmp/y.dylib",
                                  "ZDOTDIR": "/tmp/z", "PATH": "/tmp/bin:/usr/bin", "LANG": "en_US.UTF-8"])
        XCTAssertEqual(e, ["HOME": "/Users/a", "LANG": "en_US.UTF-8", "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"])
    }
}
