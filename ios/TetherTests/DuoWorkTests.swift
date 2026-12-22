import XCTest
import TetherCore
@testable import Tether

/// Duo: work hours decide whose texts may notify, and tags/templates keep what the owner chose.
final class DuoWorkTests: XCTestCase {
    private let d = UserDefaults.standard
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }

    override func tearDown() {
        for k in [DuoWork.onKey, DuoWork.startKey, DuoWork.endKey, DuoWork.daysKey, DuoTags.key, "duo.inbox.pinned"] { d.removeObject(forKey: k) }
        super.tearDown()
    }

    private func date(_ weekdayOffset: Int, _ h: Int, _ m: Int) -> Date {
        // 2026-12-14 is a Monday.
        cal.date(from: DateComponents(year: 2026, month: 12, day: 14 + weekdayOffset, hour: h, minute: m))!
    }

    func testInsideAndOutsideWorkHours() {
        d.set(9 * 60, forKey: DuoWork.startKey); d.set(17 * 60, forKey: DuoWork.endKey)
        d.set([2, 3, 4, 5, 6], forKey: DuoWork.daysKey)   // Monday to Friday
        XCTAssertTrue(DuoWork.inside(date(0, 10, 0), calendar: cal))
        XCTAssertFalse(DuoWork.inside(date(0, 8, 59), calendar: cal))
        XCTAssertFalse(DuoWork.inside(date(0, 17, 0), calendar: cal))
        XCTAssertFalse(DuoWork.inside(date(5, 10, 0), calendar: cal), "Saturday is off")
    }

    func testAnOvernightShiftWrapsPastMidnight() {
        d.set(22 * 60, forKey: DuoWork.startKey); d.set(6 * 60, forKey: DuoWork.endKey)
        d.set([2], forKey: DuoWork.daysKey)
        XCTAssertTrue(DuoWork.inside(date(0, 23, 0), calendar: cal))
        XCTAssertTrue(DuoWork.inside(date(0, 3, 0), calendar: cal))
        XCTAssertFalse(DuoWork.inside(date(0, 12, 0), calendar: cal))
    }

    func testOutsideWorkHoursOnlyPinnedAndVipNotify() {
        d.set(true, forKey: DuoWork.onKey)
        d.set(0, forKey: DuoWork.startKey); d.set(1, forKey: DuoWork.endKey)   // practically never "inside"
        let now = date(0, 12, 0)
        XCTAssertFalse(DuoWork.allows(address: "+989121234567", at: now))
        d.set([PhoneNumber.matchKey("+989121234567")], forKey: "duo.inbox.pinned")
        XCTAssertTrue(DuoWork.allows(address: "+989121234567", at: now), "pinned")
        DuoTags.toggle("VIP", for: ["09125550000"])
        XCTAssertTrue(DuoWork.allows(address: "+989125550000", at: now), "tagged VIP, whatever the number's format")
        d.set(false, forKey: DuoWork.onKey)
        XCTAssertTrue(DuoWork.allows(address: "+989000000000", at: now), "off means everyone")
    }

    func testTagsToggleOnAndOff() {
        DuoTags.toggle("Family", for: ["0912 111 2222"])
        XCTAssertEqual(DuoTags.tags(for: "+98 912 111 2222"), ["Family"])
        DuoTags.toggle("Family", for: ["0912 111 2222"])
        XCTAssertEqual(DuoTags.tags(for: "09121112222"), [])
    }
}
