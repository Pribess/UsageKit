import XCTest
@testable import UsageKit

final class UsageChartInterpolationTests: XCTestCase {
    func testMissingFiveHourWindowDoesNotInterpolateToZero() throws {
        let base = Date(timeIntervalSince1970: 0)
        let points = [
            UsageDataPoint(timestamp: base, pct5h: 0.8, pct7d: 0.25),
            UsageDataPoint(timestamp: base.addingTimeInterval(2), pct5h: nil, pct7d: 0.75)
        ]
        let result = try XCTUnwrap(UsageChartInterpolation.interpolateValues(
            at: base.addingTimeInterval(1), in: points
        ))
        XCTAssertNil(result.pct5h)
        XCTAssertEqual(result.pct7d, 0.5)
    }

    @MainActor
    func testDownsamplingIgnoresMissingWindowsAndKeepsRealZeros() throws {
        let service = UsageHistoryService()
        let now = Date()
        service.history.dataPoints = (0...TimeRange.hour1.targetPointCount).map { i in
            UsageDataPoint(timestamp: now, pct5h: i == 0 ? 0.5 : nil, pct7d: 0)
        }
        let point = try XCTUnwrap(service.downsampledPoints(for: .hour1).first)
        XCTAssertEqual(point.pct5h, 0.5)
        XCTAssertEqual(point.pct7d, 0)
    }

    func testInterpolateValuesClampsNegativeOvershootAfterReset() {
        let base = Date(timeIntervalSince1970: 0)
        let points = [
            UsageDataPoint(timestamp: base, pct5h: 0.3, pct7d: 0.3),
            UsageDataPoint(timestamp: base.addingTimeInterval(1), pct5h: 0.7, pct7d: 0.7),
            UsageDataPoint(timestamp: base.addingTimeInterval(2), pct5h: 0.0, pct7d: 0.0),
            UsageDataPoint(timestamp: base.addingTimeInterval(3), pct5h: 1.0, pct7d: 1.0),
        ]

        XCTAssertLessThan(
            UsageChartInterpolation.catmullRom(0.3, 0.7, 0.0, 1.0, t: 0.966),
            0
        )

        let interpolated = UsageChartInterpolation.interpolateValues(
            at: base.addingTimeInterval(1.966),
            in: points
        )

        XCTAssertEqual(interpolated?.pct5h, 0)
        XCTAssertEqual(interpolated?.pct7d, 0)
    }

    func testInterpolateValuesClampsPositiveOvershootToHundredPercent() {
        let base = Date(timeIntervalSince1970: 0)
        let points = [
            UsageDataPoint(timestamp: base, pct5h: 0.0, pct7d: 0.0),
            UsageDataPoint(timestamp: base.addingTimeInterval(1), pct5h: 0.5, pct7d: 0.5),
            UsageDataPoint(timestamp: base.addingTimeInterval(2), pct5h: 1.0, pct7d: 1.0),
            UsageDataPoint(timestamp: base.addingTimeInterval(3), pct5h: 0.0, pct7d: 0.0),
        ]

        XCTAssertGreaterThan(
            UsageChartInterpolation.catmullRom(0.0, 0.5, 1.0, 0.0, t: 0.911),
            1
        )

        let interpolated = UsageChartInterpolation.interpolateValues(
            at: base.addingTimeInterval(1.911),
            in: points
        )

        XCTAssertEqual(interpolated?.pct5h, 1)
        XCTAssertEqual(interpolated?.pct7d, 1)
    }
}
