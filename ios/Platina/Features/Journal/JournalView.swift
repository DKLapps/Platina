import SwiftUI
import SwiftData
import DesignTokens
import DesignSupport
import DesignComponents
import PlatinaCore
import PlatinaStore

/// The whole journal by month (docs/domains/screens.md §3.5): every day in every game, or in one.
struct JournalView: View {
    /// One game's days; nil for all.
    let gameId: String?
    /// Off where the game is right under this screen.
    let opensGame: Bool

    @Environment(AppModel.self) private var app
    @Query private var games: [GameRecord]
    @Query private var sessions: [PlaySessionRecord]
    @State private var months: [JournalDays.Month]?
    @State private var openedDay: JournalDay.Key?

    init(gameId: String? = nil, opensGame: Bool = true) {
        self.gameId = gameId
        self.opensGame = opensGame
        if let gameId {
            _games = Query(filter: #Predicate<GameRecord> { $0.id == gameId })
            _sessions = Query(filter: #Predicate<PlaySessionRecord> { $0.gameId == gameId && $0.endedAt != nil })
        } else {
            _sessions = Query(filter: #Predicate<PlaySessionRecord> { $0.endedAt != nil })
        }
    }

    /// What the journal depends on: the sessions and each game's earned trophies.
    private var loadKey: Int {
        var hasher = Hasher()
        for game in games {
            hasher.combine(game.id)
            hasher.combine(game.earned.total)
            hasher.combine(game.detailsLastUpdated)
        }
        for session in sessions { hasher.combine(session.journalSession) }
        return hasher.finalize()
    }

    var body: some View {
        let byId = Dictionary(games.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        ScrollView {
            LazyVStack(alignment: .leading, spacing: AppSpacing.xl) {
                if let months {
                    if months.isEmpty {
                        EmptyState(
                            icon: "clock.arrow.circlepath",
                            title: String(localized: "journal.empty.title"),
                            description: String(localized: "game.sessions.empty.message")
                        )
                    }
                    ForEach(months) { month in
                        VStack(alignment: .leading, spacing: AppSpacing.md) {
                            SectionHeader(DayText.month(month.id))
                            CardList(month.days, layout: .section, onOpen: { openedDay = $0.id }) { (day: JournalDay) in
                                JournalRow(day: day, art: gameId == nil ? byId[day.gameId]?.tileArt ?? GameArt(key: "game-\(day.gameId)", url: nil) : nil)
                            }
                        }
                    }
                } else {
                    CardListSkeleton(layout: .section, count: 8)
                }
            }
            .screenPadding()
            .readableWidth()
            .padding(.bottom, AppSpacing.xxl)
        }
        .background(AppColors.Background.page)
        .navigationTitle(Text("journal.title"))
        .task(id: loadKey) {
            guard let days = try? app.store.journal(gameId: gameId) else { return }
            months = JournalDays.months(days)
        }
        .navigationDestination(item: $openedDay) { key in
            JournalDayView(key: key, opensGame: opensGame)
        }
    }
}
