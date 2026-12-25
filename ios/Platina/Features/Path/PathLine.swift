import SwiftUI
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaShared
import PlatinaAssistant
import PlatinaCore
import PlatinaStore

// The path's line (docs/domains/screens.md §3.1): marks one under another with a line between them, a
// chapter's steps on it where the game has a walkthrough, the trophies left where it has none.

/// The width of the line's column: a mark, with its row at least that high.
enum PathMetrics {
    static let mark = AppIconSize.Tile.sm
    /// Steps shown under the current one before "N more".
    static let stepsAhead = 5
    /// Trophies shown before "N more".
    static let trophies = 4
}

/// One stop: its mark, the line down to the next one, the words beside it.
struct PathStop<Mark: View, Content: View>: View {
    var isLast = false
    @ViewBuilder let mark: Mark
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            mark
                .frame(width: PathMetrics.mark, height: PathMetrics.mark)
                .accessibilityHidden(true)
            content
                .frame(maxWidth: .infinity, minHeight: PathMetrics.mark, alignment: .leading)
        }
        .padding(.bottom, isLast ? 0 : AppSpacing.lg)
        .background(alignment: .topLeading) {
            if !isLast {
                Capsule()
                    .fill(AppColors.Background.containerStrong)
                    .frame(width: AppSpacing.xxs)
                    .frame(width: PathMetrics.mark)
                    .padding(.top, PathMetrics.mark + AppSpacing.xs)
                    .padding(.bottom, AppSpacing.xs)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// A stop's round mark.
struct PathMark: View {
    enum Look {
        case passed, current, ahead, warning
    }

    let systemImage: String
    let look: Look

    var body: some View {
        Icon(look == .passed ? "checkmark" : systemImage, size: AppIconSize.md, tint: .monochrome(ink), scalesWithText: false)
            .frame(width: PathMetrics.mark, height: PathMetrics.mark)
            .background(fill, in: Circle())
    }

    private var ink: Color {
        switch look {
        case .passed, .ahead: AppColors.Text.secondary
        case .current: AppColors.Text.onAccent
        case .warning: AppColors.Status.warningText
        }
    }

    private var fill: AnyShapeStyle {
        switch look {
        case .passed: AnyShapeStyle(AppColors.Background.containerStrong)
        case .current: AnyShapeStyle(AppColors.accentFill)
        case .ahead: AnyShapeStyle(AppColors.Background.container)
        case .warning: AnyShapeStyle(AppColors.Status.warningPale)
        }
    }
}

/// A row's two lines beside its mark.
struct PathWords: View {
    let title: String
    let detail: String
    var isWarning = false
    /// Cut at two lines until the row is opened.
    var isOpen = true

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xxs) {
            Text(verbatim: title)
                .font(AppTypography.bodyEmphasis)
                .foregroundStyle(isWarning ? AppColors.Status.warningText : AppColors.Text.primary)
            if !detail.isEmpty {
                Text(verbatim: detail)
                    .font(AppTypography.bodySmall)
                    .foregroundStyle(AppColors.Text.secondary)
            }
        }
        .lineLimit(isOpen ? nil : 2)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "N more" at the line's foot: the rest of a long list.
struct PathMoreStop: View {
    let title: String
    let action: () -> Void

    var body: some View {
        PathStop {
            Icon("ellipsis", size: AppIconSize.md, tint: .monochrome(AppColors.Text.secondary))
        } content: {
            Button {
                withAnimation(AppAnimation.gentleSpring) { action() }
            } label: {
                Text(verbatim: title)
                    .font(AppTypography.bodyEmphasis)
                    .foregroundStyle(AppColors.Text.action)
                    .frame(maxWidth: .infinity, minHeight: PathMetrics.mark, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

/// The line's end: the platinum, by its own name.
struct PathPlatinumStop: View {
    let game: GameRecord

    var body: some View {
        if game.definedPlatinum > 0 {
            PathStop(isLast: true) {
                Icon(TrophyType.platinum.systemImage, size: AppIconSize.xl, tint: .monochrome(TrophyType.platinum.color))
            } content: {
                PathWords(
                    title: game.trophies.first { $0.type == .platinum }?.name ?? TrophyType.platinum.title,
                    detail: TrophyType.platinum.metalTitle
                )
            }
            .accessibilityElement(children: .combine)
        }
    }
}

// MARK: - A chapter's steps

extension ChapterSteps.Step {
    /// What a step is, in a word or two: "Boss", "Ember Shard №32", "Choice: a trophy can be missed".
    var label: String {
        if let collectible {
            return String(localized: "walkthrough.collectible \(collectible.kind) \(collectible.number)")
        }
        if kind == .choice, !trophyIds.isEmpty {
            return String(localized: "steps.choice.missable")
        }
        return kind.title
    }

    /// The same inside a phrase ("Now: boss", "Next: Ember Shard №32"); a plain way on is its own
    /// first words, unless they spoil.
    var phrase: String {
        if collectible != nil { return label }
        if kind == .path, !spoiler { return rowWords.title }
        return kind.title.lowercased()
    }

    /// The step in one text: a collectible's number first, its words say only where it is.
    var listText: String {
        let text = WalkthroughText.plain(text)
        return collectible == nil ? text : "\(label). \(text)"
    }

    /// The step's words in a row: what it is over what to do; a plain way on is its own words.
    var rowWords: (title: String, detail: String) {
        let text = WalkthroughText.plain(text)
        guard kind == .path, collectible == nil else { return (label, text) }
        let split = PathPlan.split(text)
        return (split.headline, split.rest)
    }
}

/// The chapter to play now on the path: its title with the way to every chapter, the passed steps
/// in one row, the step now in a card, the rest after it.
struct PathChapter: View {
    let game: GameRecord
    let plan: Walkthrough
    let onOpenTrophy: (String) -> Void

    @Environment(AppModel.self) private var app
    @AppStorage(DisplaySettings.spoilersKey) private var showsSpoilers = false
    @State private var showsPassed = false
    @State private var showsAll = false
    /// The rows opened by a tap: a spoiler shown, a long text whole.
    @State private var opened: Set<String> = []

    private var walkthroughs: WalkthroughService { app.assistant.walkthroughs }

    var body: some View {
        let chapterId = walkthroughs.position(gameId: game.id)?.currentChapterId
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            if let chapterId, let chapter = plan.chapter(chapterId) {
                header(chapter)
                if let steps = walkthroughs.chapter(gameId: game.id, chapterId: chapterId) {
                    line(steps.steps, chapter: chapter)
                } else {
                    unbuilt(chapter)
                }
            } else {
                // Every chapter behind: what is left is the trophies.
                StatusBanner(String(localized: "walkthrough.storyDone"), status: .positive, systemImage: "flag.checkered")
                PathTrophies(game: game, onOpenTrophy: onOpenTrophy)
            }
        }
        .task(id: chapterId) {
            guard let chapterId else { return }
            await walkthroughs.fetchCachedChapter(gameId: game.id, chapterId: chapterId)
        }
    }

    private func header(_ chapter: Walkthrough.Chapter) -> some View {
        let number = (plan.chapters.firstIndex { $0.id == chapter.id } ?? 0) + 1
        let title = VStack(alignment: .leading, spacing: AppSpacing.xxs) {
            Text("walkthrough.chapter.number \(number) \(plan.chapters.count)")
                .font(AppTypography.bodySmall)
                .foregroundStyle(AppColors.Text.secondary)
            Text(verbatim: chapter.title)
                .font(AppTypography.h4)
                .foregroundStyle(AppColors.Text.primary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        let all = NavigationLink {
            WalkthroughView(gameId: game.id)
        } label: {
            HStack(spacing: AppSpacing.xs) {
                Text("path.chapters.all")
                    .font(AppTypography.bodyEmphasis)
                Icon("chevron.forward", size: AppIconSize.sm)
            }
            .foregroundStyle(AppColors.Text.action)
            .tapTarget()
        }
        .buttonStyle(.plain)
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .lastTextBaseline, spacing: AppSpacing.md) {
                title
                Spacer(minLength: 0)
                all.fixedSize()
            }
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                title
                all
            }
        }
    }

    private func line(_ steps: [ChapterSteps.Step], chapter: Walkthrough.Chapter) -> some View {
        let line = PathPlan.line(done: steps.map { walkthroughs.isStepDone($0, gameId: game.id, chapterId: chapter.id) })
        let shown = showsAll ? line.ahead.count : PathPlan.shown(of: line.ahead.count, limit: PathMetrics.stepsAhead)
        let endsWithPlatinum = plan.chapters.last?.id == chapter.id && game.definedPlatinum > 0
        let hidden = line.ahead.count - shown
        return VStack(alignment: .leading, spacing: 0) {
            if !line.passed.isEmpty {
                passedRow(line.passed.count)
                if showsPassed {
                    ForEach(line.passed, id: \.self) { index in
                        passedStep(steps[index], chapterId: chapter.id)
                    }
                }
            }
            if let current = line.current {
                PathStop(isLast: line.ahead.isEmpty && !endsWithPlatinum) {
                    PathMark(systemImage: steps[current].kind.systemImage, look: .current)
                } content: {
                    currentCard(steps[current], chapterId: chapter.id)
                }
            } else {
                PathStop(isLast: !endsWithPlatinum) {
                    PathMark(systemImage: "flag.checkered", look: .current)
                } content: {
                    chapterDone(chapter)
                }
            }
            ForEach(Array(line.ahead.prefix(shown)), id: \.self) { index in
                aheadRow(steps[index], isLast: index == line.ahead.last && !endsWithPlatinum)
            }
            if hidden > 0 {
                PathMoreStop(title: String(localized: "path.steps.more \(hidden)")) { showsAll = true }
            }
            if endsWithPlatinum {
                PathPlatinumStop(game: game)
            }
        }
    }

    // MARK: Rows

    private func passedRow(_ count: Int) -> some View {
        Button {
            withAnimation(AppAnimation.gentleSpring) { showsPassed.toggle() }
        } label: {
            PathStop {
                PathMark(systemImage: "checkmark", look: .passed)
            } content: {
                HStack(spacing: AppSpacing.sm) {
                    Text("path.steps.passed \(count)")
                        .font(AppTypography.bodyEmphasis)
                        .foregroundStyle(AppColors.Text.secondary)
                    Spacer(minLength: 0)
                    Icon(showsPassed ? "chevron.up" : "chevron.down", size: AppIconSize.sm, tint: .monochrome(AppColors.Text.secondary))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(Text(showsPassed ? "path.steps.passed.open" : "path.steps.passed.closed"))
    }

    /// A passed step: a tap on it takes the tick back.
    private func passedStep(_ step: ChapterSteps.Step, chapterId: String) -> some View {
        let words = step.rowWords
        return Button {
            HapticManager.light()
            withAnimation(AppAnimation.gentleSpring) {
                walkthroughs.setStep(step.id, done: false, gameId: game.id, chapterId: chapterId)
            }
        } label: {
            PathStop {
                PathMark(systemImage: "checkmark", look: .passed)
            } content: {
                PathWords(title: words.title, detail: words.detail, isOpen: false)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("steps.undo"))
        .transition(.opacity)
    }

    private func aheadRow(_ step: ChapterSteps.Step, isLast: Bool) -> some View {
        let isHidden = step.spoiler && !showsSpoilers && !opened.contains(step.id)
        let words = step.rowWords
        return Button {
            withAnimation(AppAnimation.gentleSpring) { _ = opened.insert(step.id) }
        } label: {
            PathStop(isLast: isLast) {
                PathMark(systemImage: step.kind.systemImage, look: step.kind.isWarning ? .warning : .ahead)
            } content: {
                PathWords(
                    title: isHidden ? step.label : words.title,
                    detail: isHidden ? String(localized: "path.step.hidden") : words.detail,
                    isWarning: step.kind.isWarning,
                    isOpen: opened.contains(step.id)
                )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func currentCard(_ step: ChapterSteps.Step, chapterId: String) -> some View {
        let isHidden = step.spoiler && !showsSpoilers && !opened.contains(step.id)
        let text = PathPlan.split(WalkthroughText.plain(step.text), minimum: 0)
        return VStack(alignment: .leading, spacing: AppSpacing.md) {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                // "Now" alone where its first words come right under it.
                Text(verbatim: step.kind == .path && step.collectible == nil
                    ? String(localized: "walkthrough.state.current")
                    : String(localized: "path.step.now \(step.phrase)"))
                    .font(AppTypography.bodySmall.weight(.semibold))
                    .foregroundStyle(step.kind.isWarning ? AppColors.Status.warningText : AppColors.Text.action)
                if isHidden {
                    Text("steps.hidden.message")
                        .font(AppTypography.body)
                        .foregroundStyle(AppColors.Text.primary)
                } else {
                    // A title over the rest: without the sentence's dot.
                    Text(verbatim: text.rest.isEmpty || !text.headline.hasSuffix(".") ? text.headline : String(text.headline.dropLast()))
                        .font(AppTypography.bodyEmphasis)
                        .foregroundStyle(AppColors.Text.primary)
                    if !text.rest.isEmpty {
                        Text(verbatim: text.rest)
                            .font(AppTypography.body)
                            .foregroundStyle(AppColors.Text.primary)
                    }
                }
            }
            .accessibilityElement(children: .combine)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: AppSpacing.sm) { cardButtons(step, chapterId: chapterId, isHidden: isHidden) }
                VStack(spacing: AppSpacing.sm) { cardButtons(step, chapterId: chapterId, isHidden: isHidden) }
            }
        }
        .padding(AppSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    @ViewBuilder
    private func cardButtons(_ step: ChapterSteps.Step, chapterId: String, isHidden: Bool) -> some View {
        if isHidden {
            DSButton(String(localized: "walkthrough.step.reveal"), systemImage: "eye", fullWidth: true) {
                withAnimation(AppAnimation.gentleSpring) { _ = opened.insert(step.id) }
            }
        } else {
            DSButton(String(localized: "steps.done"), systemImage: "checkmark", fullWidth: true) {
                HapticManager.light()
                withAnimation(AppAnimation.gentleSpring) {
                    walkthroughs.setStep(step.id, done: true, gameId: game.id, chapterId: chapterId)
                }
            }
        }
        DSButton(String(localized: "steps.open"), appearance: .secondary, fullWidth: true) {
            app.stepsGameId = game.id
        }
    }

    /// Every step ticked, and the chapter still counts as the current one: the way on.
    private func chapterDone(_ chapter: Walkthrough.Chapter) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text("walkthrough.chapter.finish")
                .font(AppTypography.bodyEmphasis)
                .foregroundStyle(AppColors.Text.primary)
            DSButton(
                String(localized: plan.chapters.last?.id == chapter.id ? "steps.end.finish" : "steps.chapter.next"),
                systemImage: "flag.checkered",
                fullWidth: true
            ) {
                withAnimation(AppAnimation.gentleSpring) {
                    walkthroughs.setChapter(chapter.id, done: true, gameId: game.id)
                }
            }
        }
        .padding(AppSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    /// The chapter's steps are not built yet: they are where the person goes through them, since a
    /// build costs a model call and this screen opens by itself.
    @ViewBuilder
    private func unbuilt(_ chapter: Walkthrough.Chapter) -> some View {
        switch walkthroughs.state(for: game.id, chapterId: chapter.id) {
        case .building(let step):
            WalkthroughBuildingCard(step: step)
        case .failed(let code):
            BuildFailureBanner(text: WalkthroughText.failure(code, steps: true), code: code, source: .chapter) {
                Task { await walkthroughs.buildChapter(gameId: game.id, chapterId: chapter.id) }
            }
        case .idle:
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                Text(verbatim: chapter.summary.isEmpty ? String(localized: "walkthrough.steps.empty") : chapter.summary)
                    .font(AppTypography.body)
                    .foregroundStyle(AppColors.Text.primary)
                if chapter.hasWarnings {
                    StatusBanner(
                        String(localized: "walkthrough.chapter.warnings \(chapter.missable.count + chapter.choices.count)"),
                        status: .warning,
                        style: .compact,
                        systemImage: "exclamationmark.triangle.fill"
                    )
                }
                DSButton(String(localized: "steps.open"), fullWidth: true) {
                    app.stepsGameId = game.id
                }
            }
            .padding(AppSpacing.lg)
            .cardStyle()
        }
    }
}

// MARK: - The trophies left

/// The trophies left on the way to the platinum: what can be missed first (when Plati's guide says
/// so), then the most common first, the platinum last. The first one is open.
struct PathTrophies: View {
    let game: GameRecord
    let onOpenTrophy: (String) -> Void

    @Environment(AppModel.self) private var app
    @AppStorage(DisplaySettings.hiddenTrophiesKey) private var showsHiddenTrophies = false
    @State private var showsAll = false

    /// The base game's; every trophy where the game has no platinum.
    private var left: [TrophyRecord] {
        game.trophies.filter { trophy in
            !trophy.isEarned && trophy.type != .platinum && (game.definedPlatinum == 0 || trophy.groupId == "default")
        }
    }

    var body: some View {
        if game.trophies.isEmpty {
            CardListSkeleton(layout: .section, count: PathMetrics.trophies)
        } else {
            let left = self.left
            let missable = Set((app.assistant.guides.guide(for: game.id)?.missable ?? []).map(\.trophyId))
            let byId = Dictionary(left.map { ($0.trophyId, $0) }, uniquingKeysWith: { first, _ in first })
            let order = PathPlan.trophies(left.map { .init(id: $0.trophyId, rate: $0.earnedRate) }, missable: missable)
                .compactMap { byId[$0] }
            let shown = showsAll ? order.count : PathPlan.shown(of: order.count, limit: PathMetrics.trophies)
            let endsWithPlatinum = game.definedPlatinum > 0
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(order.prefix(shown).enumerated()), id: \.element.key) { index, trophy in
                    stop(
                        trophy,
                        isFirst: index == 0,
                        isLast: index == order.count - 1 && !endsWithPlatinum,
                        canMiss: missable.contains(trophy.trophyId)
                    )
                }
                if order.count > shown {
                    PathMoreStop(title: String(localized: "path.trophies.more \(order.count - shown)")) { showsAll = true }
                }
                PathPlatinumStop(game: game)
            }
        }
    }

    @ViewBuilder
    private func stop(_ trophy: TrophyRecord, isFirst: Bool, isLast: Bool, canMiss: Bool) -> some View {
        let isSpoiler = trophy.isHidden && !showsHiddenTrophies
        let words = PathWords(
            title: isSpoiler ? String(localized: "trophy.hidden.title") : trophy.name,
            detail: detail(trophy, canMiss: canMiss),
            isWarning: canMiss
        )
        if isFirst {
            PathStop(isLast: isLast) {
                mark(trophy, isSpoiler: isSpoiler, canMiss: canMiss)
            } content: {
                VStack(alignment: .leading, spacing: AppSpacing.md) {
                    words
                    DSButton(String(localized: "path.trophy.how"), fullWidth: true) { onOpenTrophy(trophy.key) }
                }
                .padding(AppSpacing.lg)
                .cardStyle()
            }
        } else {
            Button {
                onOpenTrophy(trophy.key)
            } label: {
                PathStop(isLast: isLast) {
                    mark(trophy, isSpoiler: isSpoiler, canMiss: canMiss)
                } content: {
                    words
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func mark(_ trophy: TrophyRecord, isSpoiler: Bool, canMiss: Bool) -> some View {
        Icon(
            isSpoiler ? PlatinaPalette.hiddenCup : trophy.type.systemImage,
            size: AppIconSize.lg,
            tint: .monochrome(trophy.type.color),
            scalesWithText: false
        )
        .frame(width: PathMetrics.mark, height: PathMetrics.mark)
        .background(canMiss ? AnyShapeStyle(AppColors.Status.warningPale) : AnyShapeStyle(AppColors.Background.container), in: Circle())
    }

    /// "Can be missed", "34.6% of players", "yours 31 of 40".
    private func detail(_ trophy: TrophyRecord, canMiss: Bool) -> String {
        var parts: [String] = []
        if canMiss { parts.append(String(localized: "path.trophy.missable")) }
        if let rate = trophy.earnedRate { parts.append(TrophyMeta.rateText(rate)) }
        if let progress = trophy.progress {
            parts.append(String(localized: "path.trophy.counter \(progress.current) \(progress.target)"))
        }
        return parts.joined(separator: ", ")
    }
}
