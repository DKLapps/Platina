import SwiftUI
import SwiftData
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaShared
import PlatinaCore
import PlatinaStore

/// The path's games in one row: the picture and the name, the chosen one in the accent's pale.
/// DesignKit's `ChipPicker` shows symbols only.
struct PathGameChips: View {
    let games: [GameRecord]
    let selectedId: String?
    let onSelect: (String) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: AppSpacing.sm) {
                    ForEach(games) { game in
                        chip(game, isSelected: game.id == selectedId)
                            .id(game.id)
                    }
                }
            }
            .scrollClipDisabled()
            .onAppear {
                if let selectedId { proxy.scrollTo(selectedId) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("path.games.label"))
    }

    private func chip(_ game: GameRecord, isSelected: Bool) -> some View {
        Button {
            HapticManager.selection()
            withAnimation(AppAnimation.gentleSpring) { onSelect(game.id) }
        } label: {
            HStack(spacing: AppSpacing.sm) {
                RemotePhoto(key: "game-\(game.id)", url: game.iconURL)
                    .frame(width: AppIconSize.xxl, height: AppIconSize.xxl)
                    .clipShape(Circle())
                    .accessibilityHidden(true)
                Text(verbatim: Self.short(game.name))
                    .font(AppTypography.bodySmall.weight(.semibold))
                    .foregroundStyle(isSelected ? AppColors.Text.action : AppColors.Text.primary)
                    .lineLimit(1)
            }
            .padding(.leading, AppSpacing.xs)
            .padding(.trailing, AppSpacing.lg)
            .padding(.vertical, AppSpacing.xs)
            .background(
                isSelected ? AnyShapeStyle(AppColors.pale(AppColors.accent)) : AnyShapeStyle(AppColors.Background.container),
                in: Capsule()
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: game.name))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// A long name ends in dots: two chips stand side by side on a phone.
    private static func short(_ name: String, limit: Int = 24) -> String {
        name.count > limit ? name.prefix(limit - 1).trimmingCharacters(in: .whitespaces) + "…" : name
    }
}

/// The chosen game on the path: whether it runs on the console, how far the platinum is, then its
/// chapter's steps, or without a walkthrough the trophies left and the way to build one. `lastPlay`
/// stands between the two on a phone.
struct PathGame<LastPlay: View>: View {
    let game: GameRecord
    let onOpenGame: () -> Void
    let onOpenTrophy: (String) -> Void
    @ViewBuilder let lastPlay: () -> LastPlay

    @Environment(AppModel.self) private var app

    var body: some View {
        let walkthroughs = app.assistant.walkthroughs
        VStack(alignment: .leading, spacing: AppSpacing.xl) {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                if app.runningGameId == game.id { playing }
                progress
            }
            lastPlay()
            if let plan = walkthroughs.walkthrough(for: game.id) {
                PathChapter(game: game, plan: plan, onOpenTrophy: onOpenTrophy)
            } else {
                walkthroughInvitation
                PathTrophies(game: game, onOpenTrophy: onOpenTrophy)
            }
        }
        .task(id: game.id) {
            await app.sync.refreshGame(game.id)
        }
        .task(id: game.id) {
            await walkthroughs.fetchCached(gameId: game.id)
            await app.assistant.guides.fetchCached(gameId: game.id)
        }
    }

    /// "Playing now", without a time: PSN says when a play began only after it. A tap opens its
    /// session when one runs.
    @ViewBuilder
    private var playing: some View {
        let line = HStack(spacing: AppSpacing.sm) {
            Icon("circle.fill", size: AppIconSize.xs, tint: .monochrome(AppColors.Status.positive))
            Text("path.playing")
                .font(AppTypography.bodySmall.weight(.semibold))
                .foregroundStyle(AppColors.Status.positiveText)
        }
        if app.sessions.current?.gameId == game.id {
            Button {
                app.isShowingSession = true
            } label: {
                HStack(spacing: AppSpacing.xs) {
                    line
                    DisclosureChevron()
                }
                .tapTarget()
            }
            .buttonStyle(.plain)
        } else {
            line
                .accessibilityElement(children: .combine)
        }
    }

    // MARK: How far the platinum is

    private typealias Count = (earned: Int, total: Int)

    /// The base game's trophies without the platinum, as the title above counts them; the whole
    /// list where the game has no platinum, or its DLC's trophies are not loaded.
    private var count: Count {
        if let left = game.trophiesToPlatinum {
            let total = game.hasTrophyGroups
                ? game.trophies.count(where: { $0.groupId == "default" && $0.type != .platinum })
                : game.defined.total - game.definedPlatinum
            if total >= left { return (total - left, total) }
        }
        return (game.earned.total, game.defined.total)
    }

    private var title: String {
        if game.isPlatinumEarned { return String(localized: "shelf.platinum") }
        if let left = game.trophiesToPlatinum { return String(localized: "path.progress.platinum \(left)") }
        return TrophiesLeftText.line(game)
    }

    private var progress: some View {
        let count = self.count
        let words = Text(verbatim: title)
            .font(AppTypography.h4)
            .foregroundStyle(AppColors.Text.primary)
            .multilineTextAlignment(.leading)
        let numbers = HStack(spacing: AppSpacing.xs) {
            Text("walkthrough.steps.count \(count.earned) \(count.total)")
                .font(AppTypography.numbers(AppTypography.bodySmall))
                .foregroundStyle(AppColors.Text.secondary)
            DisclosureChevron()
        }
        return Button(action: onOpenGame) {
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: AppSpacing.md) {
                        words
                        Spacer(minLength: 0)
                        numbers.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: AppSpacing.xs) {
                        words
                        numbers
                    }
                }
                LinearProgressBar(
                    value: count.total > 0 ? Double(count.earned) / Double(count.total) : 0,
                    color: game.isPlatinumEarned ? TrophyType.platinum.color : AppColors.accent
                )
                .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("path.game.open"))
    }

    // MARK: No walkthrough yet

    /// Plati builds the walkthrough when asked (a model call), with the limits it has on the
    /// game's screen.
    @ViewBuilder
    private var walkthroughInvitation: some View {
        let walkthroughs = app.assistant.walkthroughs
        switch walkthroughs.state(for: game.id) {
        case .building(let step):
            WalkthroughBuildingCard(step: step)
        case .failed(let code):
            BuildFailureBanner(text: WalkthroughText.failure(code, steps: false), code: code, source: .walkthrough) {
                Task { await walkthroughs.build(gameId: game.id) }
            }
        case .idle:
            if walkthroughs.isAvailable, PlatiAvailability.current.canWrite {
                Button {
                    Task { await walkthroughs.build(gameId: game.id) }
                } label: {
                    HStack(spacing: AppSpacing.md) {
                        PlatiCreature(mood: .idle, style: .compact)
                            .frame(width: AppIconSize.xxl, height: AppIconSize.xxl)
                            .accessibilityHidden(true)
                        PathWords(
                            title: String(localized: "path.walkthrough.title"),
                            detail: String(localized: "path.walkthrough.message")
                        )
                        DisclosureChevron()
                    }
                    .padding(AppSpacing.lg)
                    .cardStyle()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// The game's last play: when, how long, and where the person stopped, in their words. Leads to its
/// day in the journal, where the note is written.
struct PathLastPlay: View {
    let onOpen: (JournalDay.Key) -> Void
    @Query private var sessions: [PlaySessionRecord]
    @Query private var earned: [TrophyRecord]

    init(gameId: String, onOpen: @escaping (JournalDay.Key) -> Void) {
        self.onOpen = onOpen
        var descriptor = FetchDescriptor<PlaySessionRecord>(
            predicate: #Predicate { $0.gameId == gameId && $0.endedAt != nil },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 20
        _sessions = Query(descriptor)
        _earned = Query(filter: #Predicate<TrophyRecord> { $0.gameId == gameId && $0.isEarned == true })
    }

    var body: some View {
        let sessions = sessions.filter { $0.isWorthShowing && $0.playedSeconds >= 60 }.map(\.journalSession)
        let trophies = earned.compactMap { $0.earnedTrophy(gameName: "") }
        if let day = JournalDays.make(sessions: sessions, trophies: trophies).first(where: { !$0.sessions.isEmpty }) {
            ProfileCard(title: title(day), detail: detail(day)) {
                onOpen(day.id)
            } leading: {
                Icon("clock.arrow.circlepath", size: AppIconSize.lg, tint: .monochrome(AppColors.accent))
            }
        }
    }

    private func title(_ day: JournalDay) -> String {
        let time = PlayTimeText.duration(day.seconds)
        return switch GameCounters.lastPlayed(day.day) {
        case .today: String(localized: "path.last.today \(time)")
        case .yesterday: String(localized: "path.last.yesterday \(time)")
        default: String(localized: "path.last.day \(DayText.short(day.day)) \(time)")
        }
    }

    /// The note, else what was earned, else the way to write one.
    private func detail(_ day: JournalDay) -> String {
        if let note = day.note { return note }
        let trophies = day.trophies.count
        guard trophies == 0 else { return "\(trophies.formatted()) \(CounterLabel.trophies(trophies))" }
        return String(localized: "path.last.note")
    }
}
