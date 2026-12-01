// @copyright André Trettin

import Charts
import SwiftUI

struct GameStatisticsCategoryBarChart: View {
    let section: GameStatisticsSection
    let points: [GameStatisticCategoryPoint]
    let metric: GameStatisticsMetric

    var body: some View {
        GameStatisticsChartCard(title: section.title, systemImage: section.systemImage) {
            if points.isEmpty {
                GameStatisticsNoChartDataView()
            } else {
                let shown = Array(points.prefix(8))
                // By key, labelled with the title: two Characters with one name merged into
                // one bar. See CODE_AUDIT_31 §8.7.
                let titles = Dictionary(shown.map { ($0.key, $0.title) }, uniquingKeysWith: { first, _ in first })
                Chart(shown) { point in
                    BarMark(
                        x: .value(metric.title, point.value(for: metric)),
                        y: .value(String(localized: "Category", bundle: .module), point.key)
                    )
                    .foregroundStyle(by: .value(String(localized: "Category", bundle: .module), point.key))
                    .accessibilityLabel(point.title)
                    .accessibilityValue(
                        metric == .duration
                            ? GameStatisticsFormat.duration(point.value)
                            : point.count.formatted()
                    )
                }
                .chartLegend(.hidden)
                .chartYAxis {
                    AxisMarks { value in
                        // Custom marks drop the default row grid lines; keep them.
                        AxisGridLine()
                        AxisValueLabel {
                            if let key = value.as(String.self) {
                                Text(verbatim: titles[key] ?? key)
                            }
                        }
                    }
                }
                .chartXAxisLabel(metric.title)
                .chartXScale(domain: .automatic(includesZero: true))
                .frame(minHeight: 260, maxHeight: 460)
            }
        }
    }
}

#Preview {
    let summary = GameStatisticsPreviewController().summary(
        referenceDate: GamePreviewData.referenceDate,
        calendar: GamePreviewData.calendar
    )
    GameStatisticsCategoryBarChart(section: .characters, points: summary.characters, metric: .duration)
        .padding()
}
