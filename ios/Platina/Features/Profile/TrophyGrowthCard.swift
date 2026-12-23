import SwiftUI
import DesignTokens
import DesignSupport
import DesignComponents
import PlatinaCore

/// The profile's hero: all the trophies over the line of how they added up; a finger on the line
/// reads any day, the periods are under it.
struct TrophyGrowthCard: View {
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
        .padding(.vertical, AppSpacing.lg)
        .cardStyle()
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
