import SwiftUI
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
/// chapter's steps, or without a walkthrough the trophies left and the way to build one.
struct PathGame: View {
    let game: GameRecord
    let onOpenGame: () -> Void
    let onOpenTrophy: (String) -> Void

    @Environment(AppModel.self) private var app

    var body: some View {
        let walkthroughs = app.assistant.walkthroughs
        VStack(alignment: .leading, spacing: AppSpacing.xl) {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                if app.runningGameId == game.id { playing }
                progress
            }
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

    private struct Count {
        let earned: Int
        let total: Int
    }

    /// The base game's trophies without the platinum, as the title above counts them; the whole
    /// list where the game has no platinum, or its DLC's trophies are not loaded.
    private var count: Count {
        if let left = game.trophiesToPlatinum {
            let total = game.hasTrophyGroups
                ? game.trophies.count(where: { $0.groupId == "default" && $0.type != .platinum })
                : game.defined.total - game.definedPlatinum
            if total >= left { return Count(earned: total - left, total: total) }
        }
        return Count(earned: game.earned.total, total: game.defined.total)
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

/// What the last play brought, as PSN counted it: the time, the trophies, and where to write down
/// where the person stopped.
struct SinceLastTimeCard: View {
    let since: AppModel.SinceLastTime
    let gameName: String
    let onNote: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            HStack(alignment: .top, spacing: AppSpacing.sm) {
                Text("path.since.title \(gameName)")
                    .font(AppTypography.bodySmall.weight(.semibold))
                    .foregroundStyle(AppColors.Text.action)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: onClose) {
                    Icon("xmark", size: AppIconSize.sm, tint: .monochrome(AppColors.Text.secondary))
                        .padding(AppSpacing.lg)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(-AppSpacing.lg)
                .accessibilityLabel(Text("common.close"))
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: AppSpacing.lg) { facts }
                VStack(alignment: .leading, spacing: AppSpacing.md) { facts }
            }
            Divider()
            Button(action: onNote) {
                Label {
                    Text("path.since.note")
                        .font(AppTypography.bodyEmphasis)
                } icon: {
                    Icon("square.and.pencil", size: AppIconSize.md)
                }
                .foregroundStyle(AppColors.Text.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .tapTarget()
            }
            .buttonStyle(.plain)
        }
        .padding(AppSpacing.lg)
        .cardStyle()
    }

    @ViewBuilder
    private var facts: some View {
        if since.seconds >= 60 {
            fact(PlayTimeText.duration(since.seconds), String(localized: "path.since.source"))
        }
        if !since.trophyNames.isEmpty {
            fact(
                String(localized: "path.since.trophies \(since.trophyNames.count)"),
                since.trophyNames.joined(separator: ", ")
            )
        }
    }

    private func fact(_ value: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.xxs) {
            Text(verbatim: value)
                .font(AppTypography.numbers(AppTypography.h4))
                .foregroundStyle(AppColors.Text.primary)
                .fixedSize()
            Text(verbatim: detail)
                .font(AppTypography.caption)
                .foregroundStyle(AppColors.Text.secondary)
                .lineLimit(3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
