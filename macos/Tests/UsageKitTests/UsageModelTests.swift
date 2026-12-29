import XCTest
@testable import UsageKit

final class UsageModelTests: XCTestCase {
    func testCodexUsesDurationRegardlessOfSlotOrder() throws {
        let short = #"{"limit_window_seconds":18000,"used_percent":0}"#
        let weekly = #"{"limit_window_seconds":604800,"used_percent":85}"#
        for (primary, secondary) in [(short, weekly), (weekly, short)] {
            let json = """
                {"rate_limit":{"primary_window":\(primary),"secondary_window":\(secondary)}}
                """
            let usage = try JSONDecoder().decode(CodexUsageResponse.self, from: Data(json.utf8))
            XCTAssertEqual(usage.windows.map(\.windowLabel), ["5h", "7d"])
            XCTAssertEqual(usage.fiveHour?.pct, 0)
            XCTAssertEqual(usage.fiveHour?.remainingPercent, 100)
            XCTAssertEqual(usage.sevenDay?.pct, 0.85)
        }
    }

    func testCodexSecondaryOnlyAndEmptyLimits() throws {
        let json = """
            {"rate_limit":{"primary_window":null,"secondary_window":{"limit_window_seconds":604800,"used_percent":0}}}
            """
        let usage = try JSONDecoder().decode(CodexUsageResponse.self, from: Data(json.utf8))
        XCTAssertEqual(usage.windows.map(\.windowLabel), ["7d"])
        XCTAssertEqual(usage.sevenDay?.pct, 0)
        XCTAssertNil(usage.fiveHour)

        let empty = try JSONDecoder().decode(CodexUsageResponse.self, from: Data("{}".utf8))
        XCTAssertTrue(empty.windows.isEmpty)
        XCTAssertNil(empty.fiveHour)
        XCTAssertNil(empty.sevenDay)
    }

    func testResetDateParsesTimestampWithoutTimezoneAsUTC() throws {
        let bucket = UsageBucket(
            utilization: 25.0,
            resetsAt: "2026-03-05T18:00:00"
        )

        XCTAssertEqual(bucket.resetsAtDate, date("2026-03-05T18:00:00Z"))
    }

    func testReconcileKeepsPreviousResetWhenServerTemporarilyDropsIt() throws {
        let previousReset = date("2026-03-05T18:00:00Z")
        let previous = usageResponse(
            fiveHour: UsageBucket(utilization: 88.0, resetsAt: iso(previousReset))
        )
        let current = usageResponse(
            fiveHour: UsageBucket(utilization: 89.0, resetsAt: nil)
        )

        let reconciled = current.reconciled(
            with: previous,
            now: date("2026-03-05T17:30:00Z")
        )

        XCTAssertEqual(reconciled.fiveHour?.resetsAtDate, previousReset)
    }

    func testReconcileAdvancesResetAfterRolloverWhenServerDropsIt() throws {
        let previousReset = date("2026-03-05T18:00:00Z")
        let previous = usageResponse(
            fiveHour: UsageBucket(utilization: 100.0, resetsAt: iso(previousReset))
        )
        let current = usageResponse(
            fiveHour: UsageBucket(utilization: 2.0, resetsAt: "not-a-date")
        )

        let reconciled = current.reconciled(
            with: previous,
            now: date("2026-03-05T18:05:00Z")
        )

        XCTAssertEqual(reconciled.fiveHour?.resetsAtDate, date("2026-03-05T23:00:00Z"))
    }

    func testReconcilePreservesValidServerReset() throws {
        let previous = usageResponse(
            fiveHour: UsageBucket(utilization: 100.0, resetsAt: "2026-03-05T18:00:00Z")
        )
        let current = usageResponse(
            fiveHour: UsageBucket(utilization: 2.0, resetsAt: "2026-03-05T22:00:00Z")
        )

        let reconciled = current.reconciled(
            with: previous,
            now: date("2026-03-05T18:05:00Z")
        )

        XCTAssertEqual(reconciled.fiveHour?.resetsAtDate, date("2026-03-05T22:00:00Z"))
    }

    private func usageResponse(fiveHour: UsageBucket? = nil) -> UsageResponse {
        UsageResponse(
            fiveHour: fiveHour,
            sevenDay: nil,
            sevenDayOpus: nil,
            sevenDaySonnet: nil,
            extraUsage: nil
        )
    }

    private func date(_ value: String) -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: value) {
            return date
        }

        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)!
    }

    private func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }
}
