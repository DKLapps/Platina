import SwiftUI
import DesignTokens
import DesignSupport
import DesignComponents
import PlatinaCore

/// The statistics' one chart of trophies: how many a month, or how they added up.
struct TrophyChartCard: View {
    let months: [MonthCount]
    let growth: [TrophyGrowth.Period: [TrophyGrowth.Point]]
    @State private var kind: Kind = .months

    private enum Kind: Hashable { case months, growth }

    var body: some View {
        VStack(spacing: AppSpacing.lg) {
            SegmentedPicker(
                title: String(localized: "stats.trophies.header"),
                selection: $kind,
                options: [
                    (String(localized: "stats.chart.months"), .months),
                    (String(localized: "stats.chart.growth"), .growth),
                ]
            )
            .padding(.horizontal, AppSpacing.lg)
            switch kind {
            case .months:
                BarChart(
                    dataPoints: months.map(YearText.point),
                    series: .keyed("trophies", name: String(localized: "profile.months.series"), coloring: .solid(AppColors.accent)),
                    valueFormat: .custom { Int($0).formatted() }
                )
                .padding(.horizontal, AppSpacing.lg)
            case .growth:
                // Edge to edge, as DesignKit draws it.
                TrophyGrowthChart(growth: growth)
            }
        }
        .padding(.vertical, AppSpacing.lg)
        .cardStyle()
    }
}

/// All the trophies over the line of how they added up; a finger on the line reads any day, the
/// periods are under it.
private struct TrophyGrowthChart: View {
    let growth: [TrophyGrowth.Period: [TrophyGrowth.Point]]
    @State private var period: TrophyGrowth.Period = .year

    var body: some View {
        HeroValueChart(
            dataPoints: (growth[period] ?? []).map(Self.point),
            series: .keyed("trophies", name: String(localized: "profile.months.series"), coloring: .solid(AppColors.accent)),
            title: String(localized: "profile.growth.title"),
            valueFormat: .custom { Int($0.rounded()).formatted() },
            periods: TrophyGrowth.Period.allCases.map(\.title),
            period: Binding {
                period.title
            } set: { title in
                period = TrophyGrowth.Period.allCases.first { $0.title == title } ?? .year
            }
        )
    }

    private static func point(_ point: TrophyGrowth.Point) -> ChartValuePoint {
        ChartValuePoint(
            label: point.date.formatted(.iso8601),
            title: point.date.formatted(date: .abbreviated, time: .omitted),
            date: point.date,
            values: ["trophies": Double(point.total)]
        )
    }
}

private extension TrophyGrowth.Period {
    var title: String {
        switch self {
        case .month: String(localized: "profile.growth.month")
        case .halfYear: String(localized: "profile.growth.halfYear")
        case .year: String(localized: "profile.growth.year")
        case .all: String(localized: "profile.growth.all")
        }
    }
}
