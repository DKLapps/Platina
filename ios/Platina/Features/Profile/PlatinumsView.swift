import SwiftUI
import SwiftData
import DesignTokens
import DesignSupport
import DesignComponents
import PlatinaCore
import PlatinaStore

/// The whole shelf: every platinum by year, the newest first, with its hours (docs/domains/screens.md
/// §3.7). The same tiles as on the profile, whose "All" opens it.
struct PlatinumsView: View {
    let platinums: [EarnedTrophy]
    @Query private var games: [GameRecord]
    @State private var openedTrophy: String?

    var body: some View {
        let byId = Dictionary(games.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        ScrollView {
            LazyVStack(alignment: .leading, spacing: AppSpacing.xxl) {
                ForEach(PlatinumYear.make(platinums)) { year in
                    VStack(alignment: .leading, spacing: AppSpacing.lg) {
                        SectionHeader(String(year.id)) {
                            Text(verbatim: "\(year.platinums.count.formatted()) \(CounterLabel.platinums(year.platinums.count))")
                                .foregroundStyle(AppColors.Text.secondary)
                        }
                        PlatinumGrid(platinums: year.platinums, games: byId, showsYear: false, showsHours: true) {
                            openedTrophy = $0.id
                        }
                    }
                }
            }
            .screenPadding()
            .readableWidth()
            .padding(.bottom, AppSpacing.xxl)
        }
        .background(AppColors.Background.page)
        .navigationTitle(Text("profile.platinums.header"))
        .navigationDestination(item: $openedTrophy) { key in
            TrophyView(trophyKey: key)
        }
    }
}
