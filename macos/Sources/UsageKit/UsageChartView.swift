import SwiftUI
import Charts

struct UsageChartView: View {
    @ObservedObject var historyService: UsageHistoryService
    var show5h = true
    var show7d = true
    @State private var selectedRange: TimeRange = .day1
    @State private var hoverDate: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("", selection: $selectedRange) {
                ForEach(TimeRange.allCases) { range in
                    Text(range.rawValue).tag(range)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            let points = historyService.downsampledPoints(for: selectedRange).filter {
                (show5h && $0.pct5h != nil) || (show7d && $0.pct7d != nil)
            }

            if points.isEmpty {
                Text("No history data yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120, alignment: .center)
            } else {
                chartView(points: points)
            }
        }
    }

    @ViewBuilder
    private func chartView(points: [UsageDataPoint]) -> some View {
        let interpolated = hoverDate.flatMap {
            UsageChartInterpolation.interpolateValues(at: $0, in: points)
        }

        let gaps = noDataGaps(in: points, range: selectedRange)

        let labels = (show5h ? ["5h"] : []) + (show7d ? ["7d"] : [])
        let colors: [Color] = (show5h ? [.blue] : []) + (show7d ? [.orange] : [])

        Chart {
            ForEach(gaps, id: \.start) { gap in
                RectangleMark(
                    xStart: .value("GapStart", gap.start),
                    xEnd: .value("GapEnd", gap.end),
                    yStart: .value("Low", 0),
                    yEnd: .value("High", 100)
                )
                .foregroundStyle(.secondary.opacity(0.2))
            }

            ForEach(points) { point in
                if show5h, let pct = point.pct5h {
                    LineMark(x: .value("Time", point.timestamp), y: .value("Usage", pct * 100))
                        .foregroundStyle(by: .value("Window", "5h"))
                        .interpolationMethod(.catmullRom)
                }
            }

            ForEach(points) { point in
                if show7d, let pct = point.pct7d {
                    LineMark(x: .value("Time", point.timestamp), y: .value("Usage", pct * 100))
                        .foregroundStyle(by: .value("Window", "7d"))
                        .interpolationMethod(.catmullRom)
                }
            }

            if let iv = interpolated {
                RuleMark(x: .value("Selected", iv.date))
                    .foregroundStyle(.secondary.opacity(0.4))
                    .lineStyle(StrokeStyle(lineWidth: 1))

                if show5h, let pct = iv.pct5h {
                    PointMark(x: .value("Time", iv.date), y: .value("Usage", pct * 100))
                        .foregroundStyle(.blue)
                        .symbolSize(24)
                }

                if show7d, let pct = iv.pct7d {
                    PointMark(x: .value("Time", iv.date), y: .value("Usage", pct * 100))
                        .foregroundStyle(.orange)
                        .symbolSize(24)
                }
            }
        }
        .chartXScale(domain: Date.now.addingTimeInterval(-selectedRange.interval)...Date.now)
        .chartYScale(domain: 0...100)
        .chartYAxis {
            AxisMarks(values: [0, 25, 50, 75, 100]) { value in
                AxisValueLabel {
                    if let v = value.as(Int.self) {
                        Text("\(v)%")
                            .font(.caption2)
                    }
                }
                AxisGridLine()
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { value in
                AxisValueLabel(format: xAxisFormat)
                    .font(.caption2)
                AxisGridLine()
            }
        }
        .chartForegroundStyleScale(domain: labels, range: colors)
        .chartLegend(.visible)
        .chartPlotStyle { plot in
            plot.clipped()
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle()
                    .fill(.clear)
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let location):
                            let plotOrigin = geo[proxy.plotFrame!].origin
                            let x = location.x - plotOrigin.x
                            if let date: Date = proxy.value(atX: x) {
                                hoverDate = date
                            }
                        case .ended:
                            hoverDate = nil
                        }
                    }
            }
        }
        .overlay(alignment: .top) {
            if let iv = interpolated {
                tooltipView(date: iv.date, pct5h: iv.pct5h, pct7d: iv.pct7d)
            }
        }
        .frame(height: 120)
        .padding(.top, 4)
    }

    @ViewBuilder
    private func tooltipView(date: Date, pct5h: Double?, pct7d: Double?) -> some View {
        VStack(spacing: 2) {
            Text(date, format: tooltipDateFormat)
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                if show5h, let pct5h {
                    Label("\(Int(round(pct5h * 100)))%", systemImage: "circle.fill")
                        .foregroundStyle(.blue)
                }
                if show7d, let pct7d {
                    Label("\(Int(round(pct7d * 100)))%", systemImage: "circle.fill")
                        .foregroundStyle(.orange)
                }
            }
            .font(.system(size: 9, weight: .medium))
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 4))
    }

    // MARK: - Formatting

    private func noDataGaps(in points: [UsageDataPoint], range: TimeRange) -> [(start: Date, end: Date)] {
        let sorted = points.sorted { $0.timestamp < $1.timestamp }
        let rangeStart = Date.now.addingTimeInterval(-range.interval)
        let threshold = max(range.interval / 20, 60 * 60)
        var gaps: [(start: Date, end: Date)] = []

        if let first = sorted.first, first.timestamp.timeIntervalSince(rangeStart) > threshold {
            gaps.append((start: rangeStart, end: first.timestamp))
        }

        for i in 0..<(sorted.count - 1) {
            let gap = sorted[i + 1].timestamp.timeIntervalSince(sorted[i].timestamp)
            if gap > threshold {
                gaps.append((start: sorted[i].timestamp, end: sorted[i + 1].timestamp))
            }
        }

        if let last = sorted.last, Date.now.timeIntervalSince(last.timestamp) > threshold {
            gaps.append((start: last.timestamp, end: Date.now))
        }

        return gaps
    }

    private var xAxisFormat: Date.FormatStyle {
        switch selectedRange {
        case .hour1:
            return .dateTime.hour().minute()
        case .hour6, .day1:
            return .dateTime.hour()
        case .day7:
            return .dateTime.weekday(.abbreviated)
        case .day30:
            return .dateTime.day().month(.abbreviated)
        }
    }

    private var tooltipDateFormat: Date.FormatStyle {
        switch selectedRange {
        case .hour1, .hour6, .day1:
            return .dateTime.hour().minute()
        case .day7:
            return .dateTime.weekday(.abbreviated).hour().minute()
        case .day30:
            return .dateTime.month(.abbreviated).day().hour()
        }
    }
}

struct UsageChartInterpolatedValues {
    let date: Date
    let pct5h: Double?
    let pct7d: Double?
}

enum UsageChartInterpolation {
    static func catmullRom(_ p0: Double, _ p1: Double, _ p2: Double, _ p3: Double, t: Double) -> Double {
        let t2 = t * t
        let t3 = t2 * t
        return 0.5 * (
            (2 * p1) +
            (-p0 + p2) * t +
            (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 +
            (-p0 + 3 * p1 - 3 * p2 + p3) * t3
        )
    }

    static func interpolateValues(at date: Date, in points: [UsageDataPoint]) -> UsageChartInterpolatedValues? {
        guard points.count >= 2 else { return nil }

        let sorted = points.sorted { $0.timestamp < $1.timestamp }

        for i in 0..<(sorted.count - 1) {
            if date >= sorted[i].timestamp && date <= sorted[i + 1].timestamp {
                let span = sorted[i + 1].timestamp.timeIntervalSince(sorted[i].timestamp)
                let t = span > 0 ? date.timeIntervalSince(sorted[i].timestamp) / span : 0

                let i0 = max(0, i - 1)
                let i3 = min(sorted.count - 1, i + 2)

                func interpolate(_ key: KeyPath<UsageDataPoint, Double?>) -> Double? {
                    let start = sorted[i][keyPath: key]
                    let end = sorted[i + 1][keyPath: key]
                    if t == 0 { return start }
                    if t == 1 { return end }
                    guard let start, let end else { return nil }
                    let before = sorted[i0][keyPath: key] ?? start
                    let after = sorted[i3][keyPath: key] ?? end
                    return clampToUnitInterval(catmullRom(before, start, end, after, t: t))
                }

                return UsageChartInterpolatedValues(
                    date: date,
                    pct5h: interpolate(\.pct5h),
                    pct7d: interpolate(\.pct7d)
                )
            }
        }

        return nil
    }

    private static func clampToUnitInterval(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }
}
