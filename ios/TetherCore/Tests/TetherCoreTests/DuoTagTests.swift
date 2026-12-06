#if canImport(CoreBluetooth)
import CoreBluetooth
import Foundation
import XCTest
@testable import TetherCore

/// Duo: the key tag in the Android phone's advertisement (BlePeripheral.duoTag) picks the right SIM phone.
final class DuoTagTests: XCTestCase {
    private let key = Data([4] + (1...64).map { UInt8($0) })

    func testTagIsTheFirstFourBytesOfSHA256() {
        // The same value the Android side computes (MessageDigest SHA-256, first 4 bytes).
        XCTAssertEqual(TetherLink.duoTag(key), Data([0x0e, 0xd3, 0xa6, 0xab]))
    }

    func testOnlyAnotherPhonesTagIsRefused() {
        let mine = Data([0xFF, 0xFF]) + TetherLink.duoTag(key)
        let other = Data([0xFF, 0xFF, 1, 2, 3, 4])
        XCTAssertTrue(TetherLink.advertisementMatches([CBAdvertisementDataManufacturerDataKey: mine], peerKey: key))
        XCTAssertFalse(TetherLink.advertisementMatches([CBAdvertisementDataManufacturerDataKey: other], peerKey: key))
        XCTAssertTrue(TetherLink.advertisementMatches([:], peerKey: key), "no tag (older Android build): try it")
        XCTAssertTrue(TetherLink.advertisementMatches([CBAdvertisementDataManufacturerDataKey: Data([0x4C, 0x00, 1, 2, 3, 4])], peerKey: key),
                      "someone else's manufacturer data is not a Duo tag")
        XCTAssertTrue(TetherLink.advertisementMatches([CBAdvertisementDataManufacturerDataKey: other], peerKey: nil))
    }
}
#endif
