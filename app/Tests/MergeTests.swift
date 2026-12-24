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
}
