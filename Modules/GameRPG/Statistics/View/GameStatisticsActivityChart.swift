// @copyright André Trettin

import Charts
import SwiftUI

struct GameStatisticsActivityChart: View {
    let points: [GameStatisticTimePoint]
    let metric: GameStatisticsMetric
    @State private var selectedDate: Date?

    /// The bucket the selection falls into: the latest bucket that starts at or before the
    /// selected date, so a week or month bucket answers for every day of it, not only its first
    /// day. See CODE_AUDIT_26 §5.89.
    private var selectedBucketDate: Date? {
        guard let selectedDate else { return nil }
        return GameStatisticTimePoint.bucketDate(containing: selectedDate, in: points.map(\.date))
    }

    var body: some View {
        GameStatisticsChartCard(
            title: String(localized: "Activity", bundle: .module),
            systemImage: "chart.xyaxis.line"
        ) {
            if points.isEmpty {
                GameStatisticsNoChartDataView()
            } else {
                Chart(points) { point in
                    AreaMark(
                        x: .value(String(localized: "Date", bundle: .module), point.date),
                        y: .value(metric.title, point.value(for: metric))
                    )
                    .accessibilityHidden(true)
                    .foregroundStyle(
                        .linearGradient(
                            colors: [.blue.opacity(0.35), .blue.opacity(0.04)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    LineMark(
                        x: .value(String(localized: "Date", bundle: .module), point.date),
                        y: .value(metric.title, point.value(for: metric))
                    )
                    .foregroundStyle(.blue)
                    .interpolationMethod(.monotone)
                    .accessibilityLabel(point.date.formatted(date: .abbreviated, time: .omitted))
                    .accessibilityValue(
                        metric == .duration
                            ? GameStatisticsFormat.duration(point.duration)
                            : point.sessionCount.formatted()
                    )

                    if let selectedBucketDate, point.date == selectedBucketDate {
                        PointMark(
                            x: .value(String(localized: "Selected Date", bundle: .module), point.date),
                            y: .value(metric.title, point.value(for: metric))
                        )
                        .foregroundStyle(.primary)
                        .symbolSize(80)
                        .annotation(
                            position: .top,
                            overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))
                        ) {
                            GameStatisticsSelectionLabel(
                                title: point.date.formatted(date: .abbreviated, time: .omitted),
                                value: metric == .duration
                                    ? GameStatisticsFormat.duration(point.duration)
                                    : point.sessionCount.formatted()
                            )
                        }
                    }
                }
                .chartXSelection(value: $selectedDate)
                .chartScrollableAxes(.horizontal)
                .chartXVisibleDomain(length: 60 * 60 * 24 * 90)
                // Opens on the latest 90 days; it opened on the oldest. See CODE_AUDIT_31 §8.7.
                .chartScrollPosition(initialX: (points.map(\.date).max() ?? .now).addingTimeInterval(-60 * 60 * 24 * 90))
                .chartYAxisLabel(metric.title)
                .chartYAxis {
                    AxisMarks(position: .leading)
                }
                .frame(minHeight: 260, maxHeight: 420)
                .accessibilityLabel(Text("Game activity over time", bundle: .module))
            }
        }
    }
}

#Preview {
    let summary = GameStatisticsPreviewController().summary(
        referenceDate: GamePreviewData.referenceDate,
        calendar: GamePreviewData.calendar
    )
    GameStatisticsActivityChart(points: summary.activity, metric: .duration)
        .padding()
}
