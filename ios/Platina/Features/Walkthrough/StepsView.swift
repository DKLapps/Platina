import SwiftUI
import SwiftData
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaAssistant
import PlatinaCore
import PlatinaStore

/// The walkthrough one step a screen, for the phone beside the controller (docs/domains/screens.md
/// §3.1): the game's cover, where the step stands in its chapter, its words large, and "Done",
/// which ticks it and brings the next one up. A swipe up or down turns the pages. After the
/// chapter's last step comes its end and the way into the next chapter, whose steps load as on the
/// chapter's own screen.
struct StepsView: View {
    let gameId: String

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Query private var games: [GameRecord]
    /// The chapter on the screen: the one to play now at first, then as the person goes on.
    @State private var chapterId: String?
    @State private var openedImage: WalkthroughImage?
    @State private var playingVideo: WalkthroughVideo?
    @State private var isShowingChat = false

    init(gameId: String) {
        self.gameId = gameId
        let id = gameId
        _games = Query(filter: #Predicate<GameRecord> { $0.id == id })
    }

    private var walkthroughs: WalkthroughService { app.assistant.walkthroughs }

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                content(StepsFrame(
                    size: CGSize(
                        width: proxy.size.width,
                        height: proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom
                    ),
                    top: proxy.safeAreaInsets.top,
                    bottom: proxy.safeAreaInsets.bottom
                ))
                .ignoresSafeArea(edges: .vertical)
            }
            .modifier(StepsBar())
            // The page in the cover's colour, as the game's own screen; what opens over it is outside.
            .pageColour(of: games.first?.pageArt)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Label(String(localized: "common.close"), symbol: "xmark")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        WalkthroughView(gameId: gameId)
                    } label: {
                        Label(String(localized: "path.chapters.all"), symbol: "list.bullet")
                    }
                }
            }
            .gameChat(isPresented: $isShowingChat, gameId: gameId, gameName: games.first?.name ?? "")
            .sheet(item: $playingVideo) { video in
                YouTubeVideoSheet(video: video)
            }
            .fullScreenCover(item: $openedImage) { image in
                PhotoViewer([image], selection: image.id) { item in
                    RemotePhoto(key: "walkthrough-\(item.url.absoluteString)", url: item.url, contentMode: .fit)
                } caption: { item in
                    Text("walkthrough.image.credit \(item.credit)")
                }
            }
        }
        .countsOpening(.guideOpened(.chapter), id: gameId)
        .task {
            await walkthroughs.fetchCached(gameId: gameId)
            if chapterId == nil { chapterId = startChapterId }
        }
        .task(id: chapterId) {
            guard let chapterId else { return }
            await walkthroughs.fetchCachedChapter(gameId: gameId, chapterId: chapterId)
            // As on the chapter's screen: only the chapter to play now builds by itself.
            let isCurrent = walkthroughs.position(gameId: gameId)?.currentChapterId == chapterId
            if isCurrent, walkthroughs.chapter(gameId: gameId, chapterId: chapterId) == nil {
                await walkthroughs.buildChapter(gameId: gameId, chapterId: chapterId)
            }
        }
    }

    /// The chapter to play now, or the last one when the story is behind.
    private var startChapterId: String? {
        walkthroughs.position(gameId: gameId)?.currentChapterId
            ?? walkthroughs.walkthrough(for: gameId)?.chapters.last?.id
    }

    @ViewBuilder
    private func content(_ frame: StepsFrame) -> some View {
        if let plan = walkthroughs.walkthrough(for: gameId),
           let chapter = (chapterId ?? startChapterId).flatMap({ plan.chapter($0) }) {
            if let steps = walkthroughs.chapter(gameId: gameId, chapterId: chapter.id), !steps.steps.isEmpty {
                StepsPager(
                    game: games.first,
                    plan: plan,
                    chapter: chapter,
                    steps: steps,
                    startId: firstUndone(steps),
                    frame: frame,
                    onChat: { isShowingChat = true },
                    onOpenImage: { openedImage = $0 },
                    onPlayVideo: { playingVideo = $0 },
                    onNextChapter: { finish(chapter, in: plan) }
                )
                // Another chapter, or its steps built again: from its first step to do.
                .id("\(chapter.id)-\(steps.generatedAt)")
                .transition(.opacity)
            } else {
                StepsLoading(game: games.first, chapter: chapter, frame: frame) {
                    Task { await walkthroughs.buildChapter(gameId: gameId, chapterId: chapter.id) }
                }
                .transition(.opacity)
            }
        } else {
            EmptyState(icon: "map", title: String(localized: "walkthrough.chapter.missing"))
                .screenPadding()
                .frame(width: frame.size.width, height: frame.size.height)
        }
    }

    private func firstUndone(_ steps: ChapterSteps) -> String {
        steps.steps.first { !walkthroughs.isStepDone($0, gameId: gameId, chapterId: steps.chapterId) }?.id ?? StepsPager.endId
    }

    /// The chapter behind, the next one on the screen; after the last one, back to the path.
    private func finish(_ chapter: Walkthrough.Chapter, in plan: Walkthrough) {
        if walkthroughs.position(gameId: gameId)?.state(of: chapter.id) != .done {
            walkthroughs.setChapter(chapter.id, done: true, gameId: gameId)
        }
        guard let index = plan.chapters.firstIndex(where: { $0.id == chapter.id }), index + 1 < plan.chapters.count else {
            dismiss()
            return
        }
        let next = plan.chapters[index + 1]
        withAnimation(AppAnimation.gentleSpring) { chapterId = next.id }
        AccessibilityAnnouncer.announce(next.title)
    }
}

/// The screen's size with the bars' insets: a page fills it all, its words keep clear of the bars.
struct StepsFrame: Equatable {
    let size: CGSize
    let top: CGFloat
    let bottom: CGFloat
}

/// A chapter's pages, one step each and the chapter's end.
private struct StepsPager: View {
    static let endId = "end"

    let game: GameRecord?
    let plan: Walkthrough
    let chapter: Walkthrough.Chapter
    let steps: ChapterSteps
    let frame: StepsFrame
    let onChat: () -> Void
    let onOpenImage: (WalkthroughImage) -> Void
    let onPlayVideo: (WalkthroughVideo) -> Void
    let onNextChapter: () -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @AppStorage(DisplaySettings.spoilersKey) private var showsSpoilers = false
    @State private var pageId: String?
    @State private var revealed: Set<String> = []
    @State private var isConfirmingEnd = false

    init(
        game: GameRecord?, plan: Walkthrough, chapter: Walkthrough.Chapter, steps: ChapterSteps, startId: String, frame: StepsFrame,
        onChat: @escaping () -> Void,
        onOpenImage: @escaping (WalkthroughImage) -> Void,
        onPlayVideo: @escaping (WalkthroughVideo) -> Void,
        onNextChapter: @escaping () -> Void
    ) {
        self.game = game
        self.plan = plan
        self.chapter = chapter
        self.steps = steps
        self.frame = frame
        self.onChat = onChat
        self.onOpenImage = onOpenImage
        self.onPlayVideo = onPlayVideo
        self.onNextChapter = onNextChapter
        _pageId = State(initialValue: startId)
    }

    private var walkthroughs: WalkthroughService { app.assistant.walkthroughs }
    private var nextChapter: Walkthrough.Chapter? {
        guard let index = plan.chapters.firstIndex(where: { $0.id == chapter.id }), index + 1 < plan.chapters.count else { return nil }
        return plan.chapters[index + 1]
    }

    var body: some View {
        let done = steps.steps.map { walkthroughs.isStepDone($0, gameId: steps.gameId, chapterId: chapter.id) }
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 0) {
                ForEach(Array(steps.steps.enumerated()), id: \.element.id) { index, step in
                    page(step, index: index, done: done)
                        .id(step.id)
                }
                end(done: done)
                    .id(Self.endId)
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $pageId)
        // The cover runs under the bar: no soft edge over it.
        .scrollEdgeEffectHidden(true, for: .all)
        .ignoresSafeArea(edges: .vertical)
    }

    // MARK: A step

    private func page(_ step: ChapterSteps.Step, index: Int, done: [Bool]) -> some View {
        let isHidden = step.spoiler && !showsSpoilers && !revealed.contains(step.id)
        return StepsPage(game: game, frame: frame, isCompact: step.image != nil && !isHidden) {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                StepSegments(done: done, current: index)
                Text("steps.position \(chapter.title) \(index + 1) \(done.count)")
                    .font(AppTypography.bodySmall)
                    .foregroundStyle(AppColors.Text.secondary)
                kindPill(step)
                if isHidden {
                    words(headline: String(localized: "steps.hidden.title"), rest: String(localized: "steps.hidden.message"))
                } else {
                    let text = PathPlan.split(WalkthroughText.plain(step.text))
                    words(headline: text.headline, rest: text.rest)
                    let trophies = (game?.trophies ?? []).filter { step.trophyIds.contains($0.trophyId) }
                    WalkthroughStepDetails(
                        step: step,
                        source: steps.source(step.sourceId),
                        trophies: trophies,
                        // Its number is in the pill above.
                        showsCollectible: false,
                        pictureHeight: frame.size.height * 0.2,
                        onOpenImage: onOpenImage,
                        onPlayVideo: onPlayVideo
                    )
                }
            }
        } foot: {
            VStack(spacing: AppSpacing.sm) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: AppSpacing.sm) {
                        mainButton(step, index: index, isDone: done[index], isHidden: isHidden)
                        chatButton
                            .fixedSize()
                    }
                    VStack(spacing: AppSpacing.sm) {
                        mainButton(step, index: index, isDone: done[index], isHidden: isHidden)
                        chatButton
                    }
                }
                nextHint(after: index)
            }
        }
    }

    private func words(headline: String, rest: String) -> some View {
        // Read from beside the controller: an iPad stands further away and has the room.
        let isWide = horizontalSizeClass == .regular
        let isLong = headline.count > 90
        return VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text(verbatim: headline)
                // A long first sentence is a size smaller, so the page keeps it whole.
                .font(isWide ? (isLong ? AppTypography.h2 : AppTypography.h1) : (isLong ? AppTypography.h3 : AppTypography.h2))
                .foregroundStyle(AppColors.Text.primary)
            if !rest.isEmpty {
                Text(verbatim: rest)
                    .font(isWide ? AppTypography.h4.weight(.regular) : AppTypography.body)
                    .foregroundStyle(AppColors.Text.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private func kindPill(_ step: ChapterSteps.Step) -> some View {
        HStack(spacing: AppSpacing.sm) {
            Icon(step.kind.systemImage, size: AppIconSize.md)
            Text(verbatim: step.label)
                .font(AppTypography.bodySmall.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(step.kind.isWarning ? AppColors.Status.warningText : AppColors.Text.primary)
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.sm)
        .background(
            step.kind.isWarning ? AnyShapeStyle(AppColors.Status.warningPale) : AnyShapeStyle(AppColors.Background.container),
            in: Capsule()
        )
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func mainButton(_ step: ChapterSteps.Step, index: Int, isDone: Bool, isHidden: Bool) -> some View {
        if isHidden {
            DSButton(String(localized: "walkthrough.step.reveal"), systemImage: "eye", fullWidth: true) {
                HapticManager.light()
                withAnimation(AppAnimation.gentleSpring) { _ = revealed.insert(step.id) }
            }
        } else if isDone {
            DSButton(String(localized: "steps.undo"), systemImage: "arrow.uturn.backward", appearance: .secondary, fullWidth: true) {
                walkthroughs.setStep(step.id, done: false, gameId: steps.gameId, chapterId: chapter.id)
            }
        } else {
            DSButton(String(localized: "steps.done"), systemImage: "checkmark", fullWidth: true) {
                HapticManager.success()
                walkthroughs.setStep(step.id, done: true, gameId: steps.gameId, chapterId: chapter.id)
                turn(to: index + 1)
            }
        }
    }

    private var chatButton: some View {
        DSButton(String(localized: "game.askPlati"), systemImage: "bubble.left.and.text.bubble.right", appearance: .secondary, action: onChat)
    }

    /// What comes next: a tap turns the page, as a swipe does.
    private func nextHint(after index: Int) -> some View {
        let next = index + 1 < steps.steps.count ? steps.steps[index + 1].phrase : String(localized: "steps.next.end")
        return Button {
            turn(to: index + 1)
        } label: {
            VStack(spacing: AppSpacing.xxs) {
                Icon("chevron.up", size: AppIconSize.sm)
                Text("steps.next \(next)")
                    .font(AppTypography.bodySmall)
                    .lineLimit(1)
            }
            .foregroundStyle(AppColors.Text.secondary)
            .frame(maxWidth: .infinity, minHeight: AppIconSize.Tile.sm)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func turn(to index: Int) {
        let isStep = index < steps.steps.count
        withAnimation(AppAnimation.gentleSpring) {
            pageId = isStep ? steps.steps[index].id : Self.endId
        }
        AccessibilityAnnouncer.announce(isStep ? steps.steps[index].label : String(localized: "steps.next.end"))
    }

    // MARK: The chapter's end

    private func end(done: [Bool]) -> some View {
        let firstLeft = done.firstIndex(of: false)
        let left = done.count(where: { !$0 })
        return StepsPage(game: game, frame: frame) {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                StepSegments(done: done, current: nil)
                Text(verbatim: chapter.title)
                    .font(AppTypography.bodySmall)
                    .foregroundStyle(AppColors.Text.secondary)
                words(headline: endTitle(left: left), rest: endMessage(left: left))
            }
        } foot: {
            VStack(spacing: AppSpacing.sm) {
                DSButton(
                    String(localized: nextChapter == nil ? "steps.end.finish" : "steps.chapter.next"),
                    systemImage: "flag.checkered",
                    fullWidth: true
                ) {
                    // The chapter counts as done with the steps left in it: the person says so.
                    if left > 0 { isConfirmingEnd = true } else { onNextChapter() }
                }
                .confirmationDialog(
                    Text("steps.end.stepsLeft \(left)"),
                    isPresented: $isConfirmingEnd,
                    titleVisibility: .visible
                ) {
                    Button(String(localized: nextChapter == nil ? "steps.end.finish" : "steps.chapter.next"), action: onNextChapter)
                } message: {
                    Text("steps.end.confirm.message")
                }
                if let firstLeft {
                    DSButton(String(localized: "steps.end.left"), appearance: .secondary, fullWidth: true) { turn(to: firstLeft) }
                }
            }
        }
    }

    private func endTitle(left: Int) -> String {
        if left > 0 { return String(localized: "steps.end.stepsLeft \(left)") }
        return String(localized: nextChapter == nil ? "steps.end.story" : "walkthrough.chapter.finish")
    }

    private func endMessage(left: Int) -> String {
        if let nextChapter { return String(localized: "steps.next \(nextChapter.title)") }
        guard let platinum = game?.trophiesToPlatinum else { return "" }
        return String(localized: "path.progress.platinum \(platinum)")
    }
}

/// The chapter's steps on their way: built by the server when nobody has built them yet.
private struct StepsLoading: View {
    let game: GameRecord?
    let chapter: Walkthrough.Chapter
    let frame: StepsFrame
    let onBuild: () -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        StepsPage(game: game, frame: frame) {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                Text(verbatim: chapter.title)
                    .font(AppTypography.h2)
                    .foregroundStyle(AppColors.Text.primary)
                    .fixedSize(horizontal: false, vertical: true)
                if !chapter.summary.isEmpty {
                    Text(verbatim: chapter.summary)
                        .font(AppTypography.body)
                        .foregroundStyle(AppColors.Text.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let game {
                    switch app.assistant.walkthroughs.state(for: game.id, chapterId: chapter.id) {
                    case .building(let step):
                        WalkthroughBuildingCard(step: step)
                    case .failed(let code):
                        BuildFailureBanner(text: WalkthroughText.failure(code, steps: true), code: code, source: .chapter, retry: onBuild)
                    case .idle:
                        DSButton(String(localized: "walkthrough.steps.build"), systemImage: "sparkles", fullWidth: true, action: onBuild)
                    }
                }
            }
        } foot: {
            EmptyView()
        }
    }
}

/// One full page: the game's cover fading into the page, the words under it, the buttons at the
/// foot. Words that do not fit scroll inside the page; they are never cut.
private struct StepsPage<Words: View, Foot: View>: View {
    let game: GameRecord?
    let frame: StepsFrame
    /// A lower cover, for a step with a picture of its own.
    var isCompact = false
    @ViewBuilder let words: Words
    @ViewBuilder let foot: Foot
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The cover's share of the page: less for a step's own picture, the least for large type.
    private var coverShare: CGFloat {
        if typeSize.isAccessibilitySize { return 0.16 }
        return isCompact ? 0.24 : 0.4
    }

    var body: some View {
        VStack(spacing: AppSpacing.lg) {
            cover
                .frame(width: frame.size.width, height: max(frame.size.height * coverShare, frame.top))
                .clipped()
                .mask {
                    LinearGradient(
                        stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.55), .init(color: .clear, location: 1)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .accessibilityHidden(true)
            ViewThatFits(in: .vertical) {
                column
                ScrollView { column }
                    .scrollBounceBehavior(.basedOnSize)
            }
            .frame(maxHeight: .infinity, alignment: .top)
            foot
                .screenPadding()
                .readableWidth()
        }
        .padding(.bottom, max(frame.bottom, AppSpacing.lg))
        .frame(width: frame.size.width, height: frame.size.height)
    }

    private var column: some View {
        words
            .frame(maxWidth: .infinity, alignment: .leading)
            .screenPadding()
            .readableWidth()
    }

    @ViewBuilder
    private var cover: some View {
        if let game {
            RemotePhoto(game.flatArt)
        } else {
            Color.clear
        }
    }
}

/// The bar lies on the cover: no background of its own, its items and the status bar light on a dark
/// cover and dark on a light one.
private struct StepsBar: ViewModifier {
    @Environment(\.pagePalette) private var palette

    func body(content: Content) -> some View {
        content
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            .toolbarColorScheme(palette.map { $0.isPictureTopLight ? .light : .dark }, for: .navigationBar)
    }
}

/// The chapter's steps as segments: done, the one on the screen, ahead.
private struct StepSegments: View {
    let done: [Bool]
    let current: Int?

    var body: some View {
        // A long chapter's segments stand closer, so each stays seen.
        HStack(spacing: done.count > 16 ? AppSpacing.xxs : AppSpacing.xs) {
            ForEach(done.indices, id: \.self) { index in
                Capsule()
                    .fill(style(index))
                    .frame(height: AppSpacing.xs)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("walkthrough.steps.progress"))
        .accessibilityValue(Text("walkthrough.steps.count \(done.count(where: { $0 })) \(done.count)"))
    }

    private func style(_ index: Int) -> AnyShapeStyle {
        if index == current { return AnyShapeStyle(AppColors.Text.primary) }
        return done[index] ? AnyShapeStyle(.accentOnPage) : AnyShapeStyle(AppColors.Background.containerStrong)
    }
}
