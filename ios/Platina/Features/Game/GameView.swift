import SwiftUI
import SwiftData
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaShared
import PlatinaCore
import PlatinaStore

enum TrophyFilter: String, CaseIterable, Hashable {
    case all, notEarned, earned

    var title: String {
        switch self {
        case .all: String(localized: "game.filter.all")
        case .notEarned: String(localized: "game.filter.notEarned")
        case .earned: String(localized: "game.filter.earned")
        }
    }
}

enum TrophySort: String, CaseIterable, Hashable {
    /// Platinum first, then gold, silver, bronze; the most common first within a type.
    case type
    /// The rarest first.
    case rarity
    /// The latest earned first; the rest after them.
    case earned

    var title: String {
        switch self {
        case .type: String(localized: "trophySort.type")
        case .rarity: String(localized: "trophySort.rarity")
        case .earned: String(localized: "trophySort.earned")
        }
    }
}

/// The parts of a game's screen under its header, picked by the chips.
enum GameSection: String, CaseIterable, Hashable {
    case trophies, guide, walkthrough, sessions, friends

    var title: String {
        switch self {
        case .trophies: String(localized: "game.section.trophies")
        case .guide: String(localized: "game.section.guide")
        case .walkthrough: String(localized: "game.section.walkthrough")
        case .sessions: String(localized: "game.section.sessions")
        case .friends: String(localized: "game.section.friends")
        }
    }

    var systemImage: String {
        switch self {
        case .trophies: "trophy"
        case .guide: "map"
        case .walkthrough: "point.bottomleft.forward.to.point.topright.scurvepath"
        case .sessions: "clock.arrow.circlepath"
        case .friends: "person.2"
        }
    }
}

/// The one big button of a game's header.
enum GameMainAction {
    case steps, trophiesLeft, share

    var title: String {
        switch self {
        case .steps: String(localized: "steps.open")
        case .trophiesLeft: String(localized: "game.main.left")
        case .share: String(localized: "game.share")
        }
    }

    var systemImage: String {
        switch self {
        case .steps: "list.bullet"
        case .trophiesLeft: "trophy"
        case .share: "square.and.arrow.up"
        }
    }
}

/// A game (docs/domains/screens.md §3.3): its header on the game's cover (progress, trophy counts, time
/// played, the main button and the person's plan), then chips for its parts: the trophies,
/// the guide, the walkthrough, the sessions and the friends who play it.
struct GameView: View {
    let gameId: String

    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Query private var games: [GameRecord]
    @Query private var plans: [GamePlanRecord]
    @Query private var sessions: [PlaySessionRecord]
    /// The person's pick; until then what is left, or everything in a game with nothing left.
    @State private var pickedFilter: TrophyFilter?
    @State private var sort: TrophySort = .type
    @State private var revealedHidden: Set<Int> = []
    /// The trophies PlayStation's Game Help covers: a mark in the list.
    @State private var helpedTrophies: Set<Int> = []
    @State private var openedTrophy: String?
    @State private var openedDay: JournalDay.Key?
    @State private var isShowingJournal = false
    @State private var isLoadingTrophies = false
    @State private var isShowingChat = false
    @State private var isShowingShare = false
    @State private var section: GameSection = ScreenshotDemo.screen?.section ?? .trophies

    /// The part under the header: on a phone, the chips first.
    private static let sectionsAnchor = "sections"
    /// How hard the platinum is, over them.
    private static let ratingAnchor = "rating"

    init(gameId: String) {
        self.gameId = gameId
        let id = gameId
        _games = Query(filter: #Predicate<GameRecord> { $0.id == id })
        _plans = Query(filter: #Predicate<GamePlanRecord> { $0.gameId == id })
        _sessions = Query(
            filter: #Predicate<PlaySessionRecord> { $0.gameId == id && $0.endedAt != nil },
            sort: \PlaySessionRecord.startedAt,
            order: .reverse
        )
    }

    private var status: GamePlanStatus { plans.first?.status ?? .none }

    private var filter: TrophyFilter {
        pickedFilter ?? (games.first?.isCompleted == true ? .all : .notEarned)
    }

    /// The journal's days in this game: its sessions and the trophies earned on each.
    private var journal: [JournalDay] {
        guard let game = games.first else { return [] }
        return JournalDays.make(
            sessions: sessions.filter(\.isWorthShowing).map(\.journalSession),
            trophies: game.trophies.compactMap { $0.earnedTrophy(gameName: game.name) }
        )
    }

    var body: some View {
        Group {
            if let game = games.first {
                // Filtered, grouped and sorted once a pass: the main column and the chips' Trophies
                // show the same list.
                let trophySections = sections(of: game)
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: AppSpacing.xl) {
                            GameHeader(
                                game: game,
                                status: status,
                                mainAction: mainAction(for: game),
                                onPlan: { newStatus in _ = try? app.store.setPlan(newStatus, for: gameId) },
                                onMain: { act(mainAction(for: game), scrolling: proxy) }
                            )
                            .gameArt(game)

                            PlatinumDifficultySection(game: game)
                                .id(Self.ratingAnchor)
                                .screenPadding()
                                .readableWidth()

                            GameCommentsCard(game: game)
                                .screenPadding()
                                .readableWidth()

                            // An iPad or a Mac window: the trophies, and beside them the guide, the
                            // walkthrough and the sessions. Narrower (a phone, a panel open beside
                            // the screen): chips over one part at a time.
                            AdaptiveColumns {
                                trophiesColumn(game, sections: trophySections)
                            } side: {
                                GuideSection(game: game)
                                WalkthroughSection(game: game)
                                sessionsSection(limit: Self.sideSessions)
                                GameFriendsSection(game: game, limit: Self.sideFriends)
                            } narrow: {
                                VStack(alignment: .leading, spacing: AppSpacing.lg) {
                                    ChipPicker(
                                        options: GameSection.allCases,
                                        selection: Binding<GameSection?>(get: { section }, set: { if let new = $0 { section = new } }),
                                        systemImage: { $0.systemImage }
                                    ) { $0.title }
                                    sectionContent(game, trophySections: trophySections)
                                }
                            }
                            // Outside the columns' ViewThatFits, which hides ids from scrollTo.
                            .id(Self.sectionsAnchor)
                            .screenPadding()
                            .readableWidth(AppLayout.wideWidth)
                            .padding(.bottom, AppSpacing.xxl)
                        }
                    }
                    // The bar's title follows the hero in a modifier of its own: its flip as the
                    // header passes under the bar re-runs that, not this whole screen.
                    .modifier(HeroTitle(title: game.name))
                    // DesignKit's mercury out of the island, on the scroll view itself: it reads
                    // the pull from its scroll geometry (8.21.0).
                    .dsRefreshable {
                        await app.sync.sync(force: true, priority: gameId)
                    }
                    // The App Store's screenshot of the guide: its chips under the bar.
                    .task {
                        guard ScreenshotDemo.screen?.showsSections == true, horizontalSizeClass == .compact else { return }
                        try? await Task.sleep(for: .seconds(1.5))
                        proxy.scrollTo(ScreenshotDemo.screen == .guide ? Self.sectionsAnchor : Self.ratingAnchor, anchor: .top)
                    }
                }
            } else {
                EmptyState(icon: "questionmark.square.dashed", title: String(localized: "game.missing"))
                    .screenPadding()
            }
        }
        // The whole page in the cover's colour, text by contrast; the chat, the sheets and the
        // screens it opens stand outside it, on the app's own page.
        .pageColour(of: games.first?.pageArt)
        // A panel beside the game on an iPad or a Mac window, a sheet on a phone.
        .gameChat(isPresented: $isShowingChat, gameId: gameId, gameName: games.first?.name ?? "")
        .sheet(isPresented: $isShowingShare) {
            if let game = games.first { GameShareSheet(game: game) }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isShowingChat = true
                } label: {
                    Label(String(localized: "game.askPlati"), symbol: "bubble.left.and.text.bubble.right")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    // The trophies' order: beside the guide on a wide screen, under their chip
                    // on a phone.
                    Picker(selection: $sort) {
                        ForEach(TrophySort.allCases, id: \.self) { sort in
                            Text(sort.title).tag(sort)
                        }
                    } label: {
                        Text("library.sort")
                    }
                    Divider()
                    Button {
                        isShowingShare = true
                    } label: {
                        Label(String(localized: "game.share"), symbol: "square.and.arrow.up")
                    }
                } label: {
                    Label(String(localized: "game.more"), symbol: "ellipsis")
                }
            }
        }
        .navigationDestination(item: $openedTrophy) { key in
            TrophyView(trophyKey: key, opensGame: false)
        }
        .navigationDestination(item: $openedDay) { key in
            JournalDayView(key: key, opensGame: false)
        }
        .navigationDestination(isPresented: $isShowingJournal) {
            JournalView(gameId: gameId, opensGame: false)
        }
        .onChange(of: section) { _, section in
            if section == .guide { ProductAnalytics.shared.capture(.guideOpened(.guide)) }
            if section == .walkthrough { ProductAnalytics.shared.capture(.guideOpened(.walkthrough)) }
        }
        // A trophy tapped in the iPhone's search opens over its game.
        .onChange(of: app.alerts.openRequest, initial: true) { _, request in
            guard let request, request.isFresh, request.gameId == gameId,
                  let key = request.trophyKey else { return }
            openedTrophy = key
        }
        .task {
            // The skeleton only for a game whose trophies are not here yet: each change of it
            // runs this screen's body again.
            let needsDetails = !(games.first?.hasCurrentDetails ?? false)
            if needsDetails { isLoadingTrophies = true }
            await app.sync.refreshGame(gameId)
            if needsDetails { isLoadingTrophies = false }
        }
        // The header's button: steps when someone has built this game's walkthrough.
        .task(id: gameId) {
            await app.assistant.walkthroughs.fetchCached(gameId: gameId)
        }
        // Here, not in its section: a section with nothing to say yet is not on the screen.
        .task(id: gameId) {
            if (games.first?.definedPlatinum ?? 0) > 0 { await app.ratings.load([gameId]) }
        }
        .countsOpening(games.first.map { .gameOpened(isPS4: $0.isPS4) }, id: gameId)
        .task(id: gameId) {
            helpedTrophies = await app.gameHelp.helpedTrophyIds(gameId: gameId)
        }
    }

    /// What the header's button offers: the steps of the walkthrough, without one the trophies
    /// left, and once there is nothing to go for, the picture to share.
    private func mainAction(for game: GameRecord) -> GameMainAction {
        if game.isPlatinumEarned || game.isCompleted { return .share }
        return app.assistant.walkthroughs.walkthrough(for: gameId) == nil ? .trophiesLeft : .steps
    }

    private func act(_ action: GameMainAction, scrolling proxy: ScrollViewProxy) {
        switch action {
        case .steps:
            app.stepsGameId = gameId
        case .trophiesLeft:
            pickedFilter = .notEarned
            section = .trophies
            withAnimation(AppAnimation.gentleSpring) { proxy.scrollTo(Self.sectionsAnchor, anchor: .top) }
        case .share:
            isShowingShare = true
        }
    }

    /// How many sessions the side column shows; the chips' Sessions shows them all.
    private static let sideSessions = 5
    /// How many of the ranking the side column shows; the chips' Friends shows it all.
    private static let sideFriends = 5

    /// The part the chips picked.
    @ViewBuilder
    private func sectionContent(_ game: GameRecord, trophySections: [TrophySection]) -> some View {
        switch section {
        case .trophies:
            trophiesColumn(game, sections: trophySections)
        case .guide:
            GuideSection(game: game)
        case .walkthrough:
            WalkthroughSection(game: game)
        case .sessions:
            sessionsSection(limit: nil)
        case .friends:
            GameFriendsSection(game: game)
        }
    }

    /// The trophies with their filter: the main column, or the chips' Trophies.
    @ViewBuilder
    private func trophiesColumn(_ game: GameRecord, sections: [TrophySection]) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            SegmentedPicker(
                title: String(localized: "game.filter.title"),
                selection: Binding(get: { filter }, set: { pickedFilter = $0 }),
                options: TrophyFilter.allCases.map { (label: $0.title, value: $0) }
            )
            trophies(of: game, sections: sections)
        }
    }

    /// The game's sessions, the latest first: `limit` of them beside the trophies, all of them
    /// under the chips.
    @ViewBuilder
    private func sessionsSection(limit: Int?) -> some View {
        let days = journal
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            if let limit {
                SectionHeader(GameSection.sessions.title, systemImage: GameSection.sessions.systemImage) {
                    if days.count > limit {
                        DSButton(String(localized: "journal.all"), appearance: .flat, size: .small) { isShowingJournal = true }
                    }
                }
            }
            if days.isEmpty {
                EmptyState(
                    icon: "clock.arrow.circlepath",
                    title: String(localized: "journal.empty.title"),
                    description: String(localized: "game.sessions.empty.message"),
                    style: limit == nil ? .standard : .compact
                )
            } else {
                CardList(limit.map { Array(days.prefix($0)) } ?? days, layout: .section, onOpen: { openedDay = $0.id }) { (day: JournalDay) in
                    JournalRow(day: day, art: nil)
                }
            }
        }
    }

    @ViewBuilder
    private func trophies(of game: GameRecord, sections: [TrophySection]) -> some View {
        if game.trophies.isEmpty {
            if isLoadingTrophies || game.detailsLastUpdated == nil {
                CardListSkeleton(layout: .section, count: 6)
            } else {
                EmptyState(icon: "trophy", title: String(localized: "game.empty.noneEarned"))
            }
        } else {
            if sections.isEmpty {
                if filter == .notEarned {
                    EmptyState(icon: "checkmark.seal", title: String(localized: "game.empty.allEarned"))
                } else {
                    EmptyState(icon: "trophy", title: String(localized: "game.empty.noneEarned"))
                }
            } else {
                ForEach(sections) { section in
                    TrophySectionView(
                        section: section,
                        showsHeader: game.groups.count > 1,
                        revealedHidden: $revealedHidden,
                        helpedTrophies: helpedTrophies,
                        onOpen: { openedTrophy = $0 }
                    )
                }
            }
        }
    }

    private func sections(of game: GameRecord) -> [TrophySection] {
        let visible = game.trophies.filter { trophy in
            switch filter {
            case .all: true
            case .notEarned: !trophy.isEarned
            case .earned: trophy.isEarned
            }
        }
        let byGroup = Dictionary(grouping: visible, by: \.groupId)
        // The base game ("default") first, then the DLC in their order ("001", "002"…).
        let groupIds = game.groups.isEmpty ? Array(byGroup.keys) : game.groups.map(\.groupId)
        let groupOrder = groupIds.sorted { lhs, rhs in
            if (lhs == "default") != (rhs == "default") { return lhs == "default" }
            return lhs < rhs
        }
        return groupOrder.compactMap { id in
            guard let items = byGroup[id], !items.isEmpty else { return nil }
            let group = game.groups.first { $0.groupId == id }
            return TrophySection(id: id, title: sectionTitle(group), trophies: items.sorted(by: sort.areInIncreasingOrder))
        }
    }

    private func sectionTitle(_ group: TrophyGroupRecord?) -> String? {
        guard let group else { return nil }
        return group.isBaseGame ? String(localized: "game.group.base") : group.name
    }
}

extension TrophySort {
    func areInIncreasingOrder(_ lhs: TrophyRecord, _ rhs: TrophyRecord) -> Bool {
        switch self {
        case .type:
            if lhs.type != rhs.type { return lhs.type < rhs.type }
            return (lhs.earnedRate ?? 100) > (rhs.earnedRate ?? 100)
        case .rarity:
            return (lhs.earnedRate ?? 100) < (rhs.earnedRate ?? 100)
        case .earned:
            switch (lhs.earnedAt, rhs.earnedAt) {
            case let (left?, right?): return left > right
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil): return lhs.trophyId < rhs.trophyId
            }
        }
    }
}

/// The bar's title on a game's screen: empty while the header with the game's name is under the
/// bar, the name once it has scrolled away. Its own state, so the flip mid-scroll redraws the bar
/// alone.
private struct HeroTitle: ViewModifier {
    let title: String
    @State private var isHeroUnderBar = true

    func body(content: Content) -> some View {
        content
            .heroScrollEdge(isHeroUnderBar: $isHeroUnderBar)
            .navigationTitle(Text(verbatim: isHeroUnderBar ? "" : title))
    }
}

/// The trophies of one group (the base game or a DLC) under the current filter.
struct TrophySection: Identifiable {
    let id: String
    let title: String?
    let trophies: [TrophyRecord]
}

private extension View {
    /// The game's art behind its header (`.heroBackground(picture:)`, `GameRecord.pageArt`). Where
    /// the store has the game hub's cover in two layers, the hero character stands in front of its
    /// backdrop, whole under the bars (DesignKit 8.17.0): the cover cropped to a phone's width
    /// showed a shoulder. The character shows once it is there.
    @ViewBuilder
    func gameArt(_ game: GameRecord) -> some View {
        if game.backdropURL != nil, let character = game.characterURL {
            heroBackground(clearHeight: GameHeader.room) {
                RemotePhoto(game.pageArt)
            } subject: {
                RemotePhoto(key: "game-character-\(game.id)", url: character)
            }
        } else {
            heroBackground(clearHeight: GameHeader.room) {
                RemotePhoto(game.pageArt)
            }
        }
    }
}

/// The top of a game's screen, as a film's page in the TV app (`.heroBackground(picture:)`):
/// the game's art from the top of the screen with its title logo (the name where it has none) at
/// the foot of the art's room, then centred on the page's colour, which the art flows into: the main button
/// with the plan beside it, and one frosted card with the progress, the trophy counts and the
/// numbers, across the hero's foot, where the art fades into the page behind it.
private struct GameHeader: View {
    let game: GameRecord
    let status: GamePlanStatus
    let mainAction: GameMainAction
    let onPlan: (GamePlanStatus) -> Void
    let onMain: () -> Void

    /// The art's own room below the bars, sharp with nothing over it but the logo at its foot:
    /// tall, so the logo, the buttons and the card stand low and the card meets the page.
    static let room = AppSpacing.xxxl * 11

    private var progressColor: Color { game.isPlatinumEarned ? TrophyType.platinum.color : AppColors.accent }

    var body: some View {
        VStack(spacing: AppSpacing.lg) {
            GameTitleLogo(game: game)
                .frame(maxWidth: .infinity, minHeight: Self.room - AppSpacing.lg, alignment: .bottom)

            // The main button and the plan side by side, one height; the plan keeps only its symbol
            // where its name does not fit beside the button.
            ViewThatFits(in: .horizontal) {
                actions(showsPlanTitle: true)
                actions(showsPlanTitle: false)
            }

            // On a card, not on the art, where the counts and the bar were lost: across the hero's
            // foot, half on the art and half on the page, frosted (DesignKit `.heroFoot()`).
            StatsStrip(items: stats) {
                VStack(alignment: .leading, spacing: AppSpacing.md) {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: AppSpacing.md) {
                            completion
                            Spacer(minLength: 0)
                            counts
                        }
                        VStack(alignment: .leading, spacing: AppSpacing.sm) {
                            completion
                            counts
                        }
                    }
                    LinearProgressBar(value: Double(game.progress) / 100, color: progressColor)
                }
            }
            .heroFoot()
        }
        .screenPadding()
        .readableWidth()
        // No padding at the foot: the art fades into the page behind the card, which ends the
        // hero.
    }

    private func actions(showsPlanTitle: Bool) -> some View {
        HStack(spacing: AppSpacing.sm) {
            DSButton(mainAction.title, systemImage: mainAction.systemImage, fullWidth: true, action: onMain)
            Menu {
                ForEach(GamePlanStatus.allCases, id: \.self) { option in
                    Button {
                        onPlan(option)
                    } label: {
                        Label(option.title, symbol: option.systemImage)
                    }
                }
            } label: {
                if showsPlanTitle {
                    Label {
                        Text(verbatim: status.title)
                    } icon: {
                        Icon(status.systemImage, size: AppIconSize.md)
                    }
                } else {
                    Icon(status.systemImage, size: AppIconSize.md)
                }
            }
            .dsButton(.secondary, role: .neutral)
            .fixedSize()
            .accessibilityLabel(Text(verbatim: status.title))
        }
    }

    /// "64% completed".
    private var completion: some View {
        HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xs) {
            Text(verbatim: PercentText.whole(game.progress))
                .font(AppTypography.h4)
                .monospacedDigit()
                .foregroundStyle(AppColors.Text.primary)
            Text("game.stat.progress")
                .font(AppTypography.caption)
                .foregroundStyle(AppColors.Text.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var counts: some View {
        TrophyCountsLine(earned: game.earned, defined: game.defined)
            .font(AppTypography.bodyEmphasis)
            .foregroundStyle(AppColors.Text.primary)
    }

    /// 42 h played · yesterday last played · 37 launches: what PSN knows, short enough that every
    /// number keeps its size.
    private var stats: [StatsStrip.Item] {
        var items: [StatsStrip.Item] = []
        if let seconds = game.playSeconds, seconds > 0 {
            items.append(.init(value: PlayTimeText.counter(seconds), title: String(localized: "game.stat.played")))
        }
        if let lastPlayed = game.lastPlayed {
            items.append(.init(value: LastPlayedText.counter(lastPlayed), title: String(localized: "game.stat.lastPlayed")))
        }
        if let count = game.playCount, count > 0 {
            items.append(.init(value: count.formatted(), title: CounterLabel.launches(count)))
        }
        return items
    }
}

/// The game's title over its art: the store's logo (a transparent picture) once it has loaded,
/// the name until then, where the game has none and where the logo would be lost on the page's
/// colour (a white one on a light page), so the hero never shows an empty box.
private struct GameTitleLogo: View {
    let game: GameRecord
    @Environment(\.pagePalette) private var palette
    @State private var logo: UIImage?

    /// The logo, if it reads on the page's colour.
    private var shownLogo: UIImage? {
        guard let image = logo ?? DesignKitPhotoLoader.cached?(key) else { return nil }
        guard let palette, let cutout = image.cgImage else { return image }
        return palette.reads(cutout) ? image : nil
    }

    private var key: String { "game-logo-\(game.id)" }

    var body: some View {
        Group {
            if let image = shownLogo {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: AppIconSize.Tile.xxxl * 4, maxHeight: AppIconSize.Tile.xxxl * 1.5)
                    .transition(.opacity)
            } else {
                Text(verbatim: game.name)
                    .font(AppTypography.h1)
                    .foregroundStyle(AppColors.Text.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .minimumScaleFactor(0.7)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: game.name))
        .accessibilityAddTraits(.isHeader)
        .animation(AppAnimation.gentleSpring, value: logo != nil)
        .task(id: game.logoURL) {
            guard logo == nil, DesignKitPhotoLoader.cached?(key) == nil, let url = game.logoURL else { return }
            logo = await DesignKitPhotoLoader.load(key: key, url: url)
        }
    }
}

/// One group's trophies in one glass card, under the group's name when the game has DLC.
private struct TrophySectionView: View {
    let section: TrophySection
    let showsHeader: Bool
    @Binding var revealedHidden: Set<Int>
    var helpedTrophies: Set<Int> = []
    let onOpen: (String) -> Void
    @AppStorage(DisplaySettings.hiddenTrophiesKey) private var showsHiddenTrophies = false

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            if showsHeader, let title = section.title {
                SectionHeader(title)
            }
            CardList(section.trophies, layout: .section) { (trophy: TrophyRecord) in
                Button {
                    tap(trophy)
                } label: {
                    let isRevealed = showsHiddenTrophies || revealedHidden.contains(trophy.trophyId)
                    let row = TrophyRow(
                        trophy: trophy,
                        isRevealed: isRevealed,
                        hasGameHelp: helpedTrophies.contains(trophy.trophyId)
                    )
                    // A hidden one shows its name first; the next tap opens it.
                    if trophy.isHidden, !trophy.isEarned, !isRevealed {
                        row
                    } else {
                        row.opensScreen()
                    }
                }
                .buttonStyle(.plain)
                // A button keeps the row's own inset to its label.
                .rowDividerInset(TrophyRow.dividerInset)
            }
        }
    }

    private func tap(_ trophy: TrophyRecord) {
        if trophy.isHidden, !trophy.isEarned, !showsHiddenTrophies, !revealedHidden.contains(trophy.trophyId) {
            revealedHidden.insert(trophy.trophyId)
        } else {
            onOpen(trophy.key)
        }
    }
}

/// One trophy: its icon (grey until earned), name, description, rarity and progress. A hidden
/// trophy not earned yet keeps its name and description under a tap, so nothing is spoiled.
struct TrophyRow: View {
    let trophy: TrophyRecord
    var isRevealed = false
    /// PlayStation's Game Help covers this trophy (shown once it is not a spoiler).
    var hasGameHelp = false

    /// Where the divider under a row starts: after the picture.
    static let dividerInset: CGFloat = ThumbnailMetrics.rowImageSize + AppSpacing.md

    private var isSpoilerHidden: Bool { trophy.isHidden && !trophy.isEarned && !isRevealed }

    var body: some View {
        ThumbnailRow(title: isSpoilerHidden ? String(localized: "trophy.hidden.title") : trophy.name) {
            if isSpoilerHidden {
                AchievementMedal(systemImage: PlatinaPalette.hiddenCup, color: trophy.type.color, isEarned: false, size: 64)
            } else {
                RemotePhoto(key: "trophy-row-\(trophy.key)", url: trophy.iconURL)
                    .saturation(trophy.isEarned ? 1 : 0)
                    .opacity(trophy.isEarned ? 1 : 0.7)
                    // The name is beside it.
                    .accessibilityHidden(true)
            }
        } details: {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                if isSpoilerHidden {
                    Text("trophy.hidden.reveal")
                        .foregroundStyle(.accentOnPage)
                } else if !trophy.detail.isEmpty {
                    Text(verbatim: trophy.detail)
                        .foregroundStyle(AppColors.Text.secondary)
                        .lineLimit(3)
                }
                if let progress = trophy.progress, !trophy.isEarned {
                    TrophyCounterBar(progress: progress, color: trophy.type.color)
                }
                MetaLine(TrophyMeta.items(for: trophy) + (hasGameHelp && !isSpoilerHidden ? [TrophyMeta.gameHelp] : []))
            }
        }
        .padding(.vertical, AppSpacing.md)
        .contentShape(Rectangle())
        .rowDividerInset(Self.dividerInset)
    }
}

/// A trophy's counter in a row: its bar and "31 of 40".
struct TrophyCounterBar: View {
    let progress: TrophyProgress
    let color: Color

    var body: some View {
        HStack(spacing: AppSpacing.sm) {
            // Still in a list: dozens of bars sweeping in at once as a game opens.
            LinearProgressBar(value: progress.fraction, color: color, height: 6, animatesOnAppear: false)
            Text(verbatim: TrophyMeta.counterText(progress))
                .monospacedDigit()
                .fixedSize()
        }
    }
}

enum TrophyMeta {
    static func items(for trophy: TrophyRecord) -> [MetaItem] {
        // Text in a colour reads at 4.5:1 on the grey card (DesignKit 8.9.0): the solid metals were
        // 2.1–3.6:1 as text, the system green 2.2:1.
        var items: [MetaItem] = [typeItem(trophy.type)]
        if let rate = trophy.earnedRate {
            items.append(.text(rateText(rate)))
        }
        if let earnedAt = trophy.earnedAt {
            items.append(.label(earnedAt.formatted(date: .abbreviated, time: .omitted), systemImage: "checkmark.circle.fill", tint: AppColors.Status.positiveText))
        }
        return items
    }

    /// The trophy's metal, in its colour.
    static func typeItem(_ type: TrophyType) -> MetaItem {
        .label(type.title, systemImage: type.systemImage, tint: readableTint[type] ?? AppColors.Text.secondary)
    }

    /// Each metal's colour as text, worked out once: `AppColors.readable` searches for the
    /// contrast and makes a new colour on every call, and every trophy row asks for one.
    private static let readableTint: [TrophyType: Color] = Dictionary(
        uniqueKeysWithValues: TrophyType.allCases.map { ($0, AppColors.readable($0.color)) }
    )

    /// The trophy has PlayStation's Game Help.
    static var gameHelp: MetaItem {
        .label(String(localized: "trophy.gameHelp.badge"), systemImage: "questionmark.bubble", tint: AppColors.Text.secondary)
    }

    /// "31 of 40", "90 104 of 100 000".
    static func counterText(_ progress: TrophyProgress) -> String {
        String(localized: "trophy.counter \(progress.current.formatted()) \(progress.target.formatted())")
    }

    static func rateText(_ rate: Double) -> String {
        String(localized: "trophy.rate \(PercentText.share(rate))")
    }

    /// The `InfoTip` on the share of players, where a screen explains it once (the trophy's
    /// facts, the rarest trophies' header), not on every row of a list.
    static var rateInfoTitle: String { String(localized: "trophy.rate.info.title") }
    static var rateInfoMessage: String { String(localized: "trophy.rate.info.message") }
}
