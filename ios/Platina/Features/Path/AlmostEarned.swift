import SwiftUI
import SwiftData
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaShared
import PlatinaCore
import PlatinaStore

enum AlmostEarned {
    /// The unearned trophies whose counter is at least half full, the fullest first.
    @MainActor
    static func sorted(_ trophies: [TrophyRecord]) -> [TrophyRecord] {
        trophies
            .filter { ($0.progress?.fraction ?? 0) >= 0.5 }
            .sorted { ($0.progress?.fraction ?? 0) > ($1.progress?.fraction ?? 0) }
    }
}

/// Every trophy almost earned, in all the games (docs/domains/screens.md §3.1). Opens from the path.
struct AlmostEarnedView: View {
    @Query(PathQueries.countedTrophies) private var countedTrophies: [TrophyRecord]
    @AppStorage(DisplaySettings.hiddenTrophiesKey) private var showsHiddenTrophies = false
    @State private var openedTrophy: String?

    var body: some View {
        ScrollView {
            CardList(AlmostEarned.sorted(countedTrophies), layout: .section, onOpen: { openedTrophy = $0.key }) { (trophy: TrophyRecord) in
                AlmostEarnedRow(trophy: trophy, isRevealed: showsHiddenTrophies, showsGame: true)
            }
            .screenPadding()
            .readableWidth()
            .padding(.bottom, AppSpacing.xxl)
        }
        .background(AppColors.Background.page)
        .navigationTitle(Text("path.almost.header"))
        .navigationDestination(item: $openedTrophy) { key in
            TrophyView(trophyKey: key)
        }
    }
}

/// A trophy whose counter is at least half full: its name, whole, the game where the rows are of
/// many, and the counter. A hidden trophy keeps its name until it is opened, as everywhere.
struct AlmostEarnedRow: View {
    let trophy: TrophyRecord
    let isRevealed: Bool
    let showsGame: Bool

    private var isSpoilerHidden: Bool { trophy.isHidden && !isRevealed }

    var body: some View {
        ThumbnailRow(title: isSpoilerHidden ? String(localized: "trophy.hidden.title") : trophy.name) {
            if isSpoilerHidden {
                AchievementMedal(systemImage: PlatinaPalette.hiddenCup, color: trophy.type.color, isEarned: false, size: ThumbnailMetrics.rowImageSize)
            } else {
                RemotePhoto(key: "trophy-row-\(trophy.key)", url: trophy.iconURL)
                    .saturation(0)
                    .opacity(0.7)
                    .accessibilityHidden(true)
            }
        } details: {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                if showsGame {
                    Text(verbatim: trophy.game?.name ?? "")
                        .lineLimit(2)
                }
                if let progress = trophy.progress {
                    TrophyCounterBar(progress: progress, color: trophy.type.color)
                }
            }
        }
        .padding(.vertical, AppSpacing.md)
        .opensScreen(dividerInset: TrophyRow.dividerInset)
    }
}
