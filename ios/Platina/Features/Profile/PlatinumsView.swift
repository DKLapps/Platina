import SwiftUI
import SwiftData
import DesignTokens
import DesignSupport
import DesignComponents
import PlatinaCore
import PlatinaStore

extension TrophyShelf.Item {
    /// A platinum on the shelf: its game and the day it was earned.
    init(platinum trophy: EarnedTrophy) {
        self.init(
            id: trophy.id,
            title: trophy.gameName,
            detail: trophy.earnedAt.formatted(.dateTime.day().month(.abbreviated).year()),
            systemImage: TrophyCupStyle.symbol,
            tier: .platinum,
            isEarned: true
        )
    }
}

/// Every platinum, the newest first, with its hours against its guide (docs/domains/screens.md
/// §3.7). Opens from the profile's shelf.
struct PlatinumsView: View {
    let platinums: [EarnedTrophy]
    @Environment(AppModel.self) private var app
    @Query private var games: [GameRecord]
    @State private var openedGame: String?

    var body: some View {
        let playTimes = Dictionary(games.map { ($0.id, $0.playSeconds) }, uniquingKeysWith: { first, _ in first })
        ScrollView {
            CardList(platinums, layout: .section, onOpen: { openedGame = $0.gameId }) { (trophy: EarnedTrophy) in
                EarnedTrophyRow(
                    trophy: trophy,
                    title: trophy.gameName,
                    detail: trophy.earnedAt.formatted(date: .long, time: .omitted),
                    note: pace(of: trophy.gameId, playTime: playTimes[trophy.gameId] ?? nil).map(PlatinumPaceText.line)
                )
            }
            .screenPadding()
            .readableWidth()
            .padding(.bottom, AppSpacing.xxl)
        }
        .background(AppColors.Background.page)
        .navigationTitle(Text("profile.platinums.header"))
        .navigationDestination(item: $openedGame) { gameId in
            GameView(gameId: gameId)
        }
    }

    /// A platinum's hours against its guide: the stored guide's range, else Stratege's average.
    private func pace(of gameId: String, playTime: Double?) -> PlatinumPace? {
        let guide = app.assistant.guides.guide(for: gameId)
        return PlatinumPace.make(
            playTime: playTime,
            guideMin: guide?.summary.hoursMin,
            guideMax: guide?.summary.hoursMax,
            averageHours: guide?.stratege?.averagePlatinumHours
        )
    }
}
