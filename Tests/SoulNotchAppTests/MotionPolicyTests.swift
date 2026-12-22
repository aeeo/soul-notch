import XCTest
@testable import SoulNotchApp

final class MotionPolicyTests: XCTestCase {
    func testStandardMotionKeepsExistingDurations() async {
        await MainActor.run {
            let policy = MotionPolicy(reduceMotion: false)

            XCTAssertEqual(policy.expansionDuration, 0.42)
            XCTAssertEqual(policy.collapseDuration, 0.34)
            XCTAssertEqual(policy.relayoutDuration, 0.18)
        }
    }

    func testReducedMotionUsesFinalFramesImmediately() async {
        await MainActor.run {
            let policy = MotionPolicy(reduceMotion: true)

            XCTAssertEqual(policy.expansionDuration, 0)
            XCTAssertEqual(policy.collapseDuration, 0)
            XCTAssertEqual(policy.relayoutDuration, 0)
        }
    }
}
