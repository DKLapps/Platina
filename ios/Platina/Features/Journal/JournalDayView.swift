import SwiftUI
import SwiftData
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaCore
import PlatinaStore

/// A day in a game (docs/domains/screens.md §3.5): when it was played and for how long, its trophies,
/// where the person stopped, Plati's summary, and the game's other days. What a line of the journal
/// opens, on the profile, the path and the game's screen.
struct JournalDayView: View {
    let key: JournalDay.Key
    /// Off where the game is right under this screen.
    let opensGame: Bool

    @Environment(AppModel.self) private var app
    @Query private var games: [GameRecord]
    @Query private var sessions: [PlaySessionRecord]
    @Query private var trophies: [TrophyRecord]
    @State private var route: Route?

    private enum Route: Hashable {
        case game
        case trophy(String)
        case day(JournalDay.Key)
        case journal
    }

    /// The other days shown; the rest are behind "All".
    private static let othersShown = 3

    init(key: JournalDay.Key, opensGame: Bool = true) {
        self.key = key
        self.opensGame = opensGame
        let id = key.gameId
        _games = Query(filter: #Predicate<GameRecord> { $0.id == id })
        _sessions = Query(
            filter: #Predicate<PlaySessionRecord> { $0.gameId == id && $0.endedAt != nil },
            sort: \PlaySessionRecord.startedAt
        )
        _trophies = Query(filter: #Predicate<TrophyRecord> { $0.gameId == id && $0.isEarned == true })
    }

    var body: some View {
        let game = games.first
        let days = JournalDays.make(
            sessions: sessions.filter(\.isWorthShowing).map(\.journalSession),
            trophies: trophies.compactMap { $0.earnedTrophy(gameName: game?.name ?? "") }
        )
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                if let day = days.first(where: { $0.id == key }) {
                    content(day, game: game)
                    others(days.filter { $0.id != key })
                } else {
                    EmptyState(icon: "clock.arrow.circlepath", title: String(localized: "journal.empty.title"))
                }
            }
            .screenPadding()
            .readableWidth()
            .padding(.bottom, AppSpacing.xxl)
        }
        .background(AppColors.Background.page)
        .navigationTitle(Text("journal.title"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $route) { route in
            switch route {
            case .game: GameView(gameId: key.gameId)
            case .trophy(let trophy): TrophyView(trophyKey: trophy, opensGame: false)
            case .day(let day): JournalDayView(key: day, opensGame: opensGame)
            case .journal: JournalView(gameId: key.gameId, opensGame: opensGame)
            }
        }
    }

    @ViewBuilder
    private func content(_ day: JournalDay, game: GameRecord?) -> some View {
        let records = sessions.filter { session in day.sessions.contains { $0.id == session.sessionId } }
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            Text(verbatim: DayText.title(day.day))
                .font(AppTypography.h2)
                .foregroundStyle(AppColors.Text.primary)
                .accessibilityAddTraits(.isHeader)
            if let hours = JournalText.hours(day) {
                Text(verbatim: hours)
                    .font(AppTypography.numbers(AppTypography.bodySmall))
                    .foregroundStyle(AppColors.Text.secondary)
            }
        }
        if let game {
            gameCard(game)
        }
        if !records.isEmpty {
            StatsStrip(items: [
                .init(value: PlayTimeText.duration(day.seconds), title: String(localized: "session.summary.time")),
                .init(value: day.trophies.count.formatted(), title: CounterLabel.trophies(day.trophies.count)),
                .init(value: JournalText.progress(records), title: String(localized: "session.summary.progress")),
            ])
        }
        if !day.trophies.isEmpty {
            let order = Dictionary(uniqueKeysWithValues: day.trophies.enumerated().map { ($0.element.id, $0.offset) })
            let earned = trophies.filter { order[$0.key] != nil }.sorted { (order[$0.key] ?? 0) < (order[$1.key] ?? 0) }
            CardList(earned, layout: .section, onOpen: { route = .trophy($0.key) }) { (trophy: TrophyRecord) in
                TrophyRow(trophy: trophy, isRevealed: true)
                    .opensScreen(dividerInset: TrophyRow.dividerInset)
            }
        }
        // The note shown is the one there is; a new one goes to the day's last session.
        if let noted = records.last(where: { !$0.note.isEmpty }) ?? records.last {
            SessionNoteSection(session: noted)
                .id(noted.sessionId)
        }
        if let summed = records.last(where: { $0.summary != nil }) ?? records.last {
            SessionPlatiSection(session: summed)
        }
    }

    @ViewBuilder
    private func gameCard(_ game: GameRecord) -> some View {
        let picture = RemotePhoto(game.tileArt)
            .frame(width: AppIconSize.Tile.lg, height: AppIconSize.Tile.lg)
            .clipShape(.rect(cornerRadius: AppRadius.md))
            .accessibilityHidden(true)
        if opensGame {
            ProfileCard(title: game.name, detail: String(localized: "journal.game.open")) {
                route = .game
            } leading: {
                picture
            }
        } else {
            HStack(spacing: AppSpacing.lg) {
                picture
                Text(verbatim: game.name)
                    .font(AppTypography.bodyEmphasis)
                    .foregroundStyle(AppColors.Text.primary)
                Spacer(minLength: 0)
            }
            .padding(AppSpacing.lg)
            .cardStyle()
        }
    }

    @ViewBuilder
    private func others(_ days: [JournalDay]) -> some View {
        if !days.isEmpty {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                SectionHeader(String(localized: "journal.others.header")) {
                    if days.count > Self.othersShown {
                        DSButton(String(localized: "journal.others.all"), appearance: .flat, size: .small) { route = .journal }
                    }
                }
                CardList(Array(days.prefix(Self.othersShown)), layout: .section, onOpen: { route = .day($0.id) }) { (day: JournalDay) in
                    JournalRow(day: day, art: nil)
                }
            }
        }
    }
}

enum JournalText {
    /// "from 14:59 to 22:01"; a day in several sessions, each of them.
    static func hours(_ day: JournalDay) -> String? {
        guard !day.sessions.isEmpty else { return nil }
        return day.sessions
            .map { session in
                let start = session.startedAt.formatted(date: .omitted, time: .shortened)
                let end = session.endedAt.formatted(date: .omitted, time: .shortened)
                return String(localized: "journal.hours \(start) \(end)")
            }
            .joined(separator: ", ")
    }

    /// "55 % → 58 %" over the day's sessions, "55 %" where it did not move.
    static func progress(_ sessions: [PlaySessionRecord]) -> String {
        guard let first = sessions.first, let last = sessions.last else { return "" }
        return progress(from: first.startProgress, to: last.endProgress ?? last.startProgress)
    }

    static func progress(from start: Int, to end: Int) -> String {
        start == end ? PercentText.whole(start) : "\(PercentText.whole(start)) → \(PercentText.whole(end))"
    }
}
