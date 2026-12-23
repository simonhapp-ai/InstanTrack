import XCTest
@testable import InstanTrackKit

final class LoadingCurveTests: XCTestCase {
    func testMediumThenFastThenSlowAndNeverFull() {
        func speed(_ from: Double, _ to: Double) -> Double {
            (LoadingCurve.progress(after: to) - LoadingCurve.progress(after: from)) / (to - from)
        }
        let medium = speed(0, 1.5), fast = speed(1.5, 4), slow = speed(5, 12)
        XCTAssertGreaterThan(fast, medium)
        XCTAssertGreaterThan(medium, slow)
        XCTAssertGreaterThan(slow, 0)
        let steps = stride(from: 0.0, through: 30, by: 0.1).map(LoadingCurve.progress)
        XCTAssertEqual(steps, steps.sorted(), "never goes back")
        XCTAssertEqual(steps.first, 0)
        XCTAssertLessThan(steps.last!, LoadingCurve.ceiling)
        XCTAssertLessThan(zip(steps, steps.dropFirst()).map { $1 - $0 }.max()!, 0.03, "no jumps")
    }
}
