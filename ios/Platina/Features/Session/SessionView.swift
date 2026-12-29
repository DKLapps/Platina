import SwiftUI
import SwiftData
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaStore
import PlatinaAssistant

/// The running session (docs/domains/screens.md §3.5): the clock, the goals, the trophies it brought, a
/// note for next time; a check for new trophies; the end.
struct SessionView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var note = ""
    /// The note as last saved: typing saves after a pause, not on every key.
    @State private var savedNote = ""
    @State private var isConfirmingEnd = false
    @State private var banner: String?
    @State private var openedTrophy: String?

    var body: some View {
        NavigationStack {
            Group {
                if let session = app.sessions.current {
                    content(session)
                } else {
                    EmptyState(icon: "gamecontroller", title: String(localized: "session.none"))
                        .screenPadding()
                }
            }
            .background(AppColors.Background.page)
            .navigationTitle(Text("session.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "session.minimize")) { dismiss() }
                }
                if let session = app.sessions.current {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            if session.isPaused {
                                app.sessions.resume()
                            } else {
                                app.sessions.pause()
                            }
                        } label: {
                            Label(
                                session.isPaused ? String(localized: "session.resume") : String(localized: "session.pause"),
                                symbol: session.isPaused ? "play.fill" : "pause.fill"
                            )
                        }
                    }
                }
            }
            .overlay(alignment: .top) {
                if let banner {
                    MessageBanner(message: banner, type: .success)
                        .screenPadding()
                        .readableWidth()
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .task {
                            try? await Task.sleep(for: .seconds(4))
                            self.banner = nil
                        }
                }
            }
            .animation(AppAnimation.gentleSpring, value: banner)
            .navigationDestination(item: $openedTrophy) { key in
                TrophyView(trophyKey: key, opensGame: false)
            }
            .confirmationDialog(Text("session.end.confirm"), isPresented: $isConfirmingEnd, titleVisibility: .visible) {
                Button(String(localized: "session.end")) {
                    // What was typed just now goes into the journal too.
                    saveNote()
                    Task { await app.endSession() }
                }
            }
            .onChange(of: app.celebration) { _, celebration in
                guard let celebration else { return }
                // A platinum has a moment of its own over the whole app (PlatinumMoment.swift).
                if !celebration.isPlatinum {
                    banner = String(localized: "session.newTrophies \(celebration.trophyNames.joined(separator: ", "))")
                }
                app.celebrationShown()
            }
        }
    }

    @ViewBuilder
    private func content(_ session: PlaySessionRecord) -> some View {
        let game = try? app.store.game(session.gameId)
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                SessionHeader(session: session, game: game)
                    .celebration(trigger: session.earnedTrophyIds.count)

                SessionTrophies(session: session, game: game) { openedTrophy = $0 }

                GoalsSection(session: session)

                SessionChapterCard(gameId: session.gameId)

                FormSection(header: String(localized: "session.note.header"), footer: String(localized: "session.note.footer")) {
                    FormTextField(
                        text: $note,
                        placeholder: String(localized: "session.note.placeholder"),
                        style: .rowMultiline(min: 2, max: 6)
                    )
                }

                VStack(spacing: AppSpacing.md) {
                    DSButton(
                        String(localized: "session.check"),
                        systemImage: "arrow.clockwise",
                        appearance: .secondary,
                        fullWidth: true,
                        isLoading: app.sessions.isChecking
                    ) {
                        Task {
                            let earned = await app.sessions.check()
                            if earned.isEmpty {
                                banner = String(localized: "session.check.nothing")
                            }
                        }
                    }
                    if let checked = app.sessions.lastCheckedAt {
                        Text("session.check.last \(Formatting.relativeTime(checked))")
                            .font(AppTypography.caption)
                            .foregroundStyle(AppColors.Text.secondary)
                    }
                    DSButton(String(localized: "session.end"), systemImage: "flag.checkered", role: .destructive, fullWidth: true) {
                        isConfirmingEnd = true
                    }
                }
            }
            .screenPadding()
            .readableWidth()
            .padding(.vertical, AppSpacing.lg)
        }
        .onAppear {
            note = session.note
            savedNote = session.note
        }
        // Saved after a pause in typing: each save writes the store and goes to iCloud, and the
        // screens on it read again.
        .task(id: note) {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            saveNote()
        }
        .onDisappear { saveNote() }
    }

    private func saveNote() {
        guard note != savedNote else { return }
        app.sessions.setNote(note)
        savedNote = note
    }
}

/// The game, the clock and the progress since the start.
private struct SessionHeader: View {
    let session: PlaySessionRecord
    let game: GameRecord?

    /// "55 % → 58 %", and only the percent while it has not moved.
    private var progress: Text {
        let start = PercentText.whole(session.startProgress)
        let now = PercentText.whole(game?.progress ?? session.startProgress)
        return start == now ? Text("session.progress.still \(now)") : Text("session.progress \(start) \(now)")
    }

    var body: some View {
        HStack(spacing: AppSpacing.lg) {
            RemotePhoto(key: "game-\(session.gameId)", url: game?.iconURL)
                .frame(width: 72, height: 72)
                .clipShape(.rect(cornerRadius: AppRadius.lg))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text(verbatim: session.gameName)
                    .font(AppTypography.bodyEmphasis)
                    .foregroundStyle(AppColors.Text.primary)
                    .lineLimit(2)
                Group {
                    if session.isPaused {
                        Text(verbatim: Formatting.clockTime(session.elapsed(at: Date())))
                    } else {
                        RelativeTime(session.clockStart, style: .clock)
                    }
                }
                .font(AppTypography.numbers(AppTypography.h2))
                .foregroundStyle(session.isPaused ? AppColors.Text.secondary : AppColors.Text.primary)
                if session.isPaused {
                    Badge(String(localized: "session.paused"), systemImage: "pause.fill", color: AppColors.Status.warning)
                }
                progress
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.Text.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(AppSpacing.lg)
        .cardStyle()
    }
}

/// The trophies the session has brought so far.
private struct SessionTrophies: View {
    let session: PlaySessionRecord
    let game: GameRecord?
    let onOpen: (String) -> Void

    var body: some View {
        let trophies = session.earnedTrophyIds.compactMap { id in game?.trophies.first { $0.trophyId == id } }
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            SectionHeader(String(localized: "session.trophies.header"), systemImage: "trophy.fill")
            if trophies.isEmpty {
                Text("session.trophies.none")
                    .font(AppTypography.bodySmall)
                    .foregroundStyle(AppColors.Text.secondary)
            } else {
                CardList(trophies, layout: .section, onOpen: { onOpen($0.key) }) { (trophy: TrophyRecord) in
                    TrophyRow(trophy: trophy, isRevealed: true)
                        .opensScreen(dividerInset: TrophyRow.dividerInset)
                }
            }
        }
    }
}

/// The session's goals: ticked when earned, or by hand; chosen from the game's trophies.
private struct GoalsSection: View {
    @Environment(AppModel.self) private var app
    let session: PlaySessionRecord
    @AppStorage(DisplaySettings.hiddenTrophiesKey) private var showsHiddenTrophies = false
    @State private var isPlanning = false
    @AppStorage(AIConsent.key) private var sendsData = false
    @State private var isShowingAISettings = false

    var body: some View {
        let goals = app.sessions.goalTrophies()
        FormSection(header: String(localized: "session.goals.header")) {
            ForEach(goals, id: \.key) { trophy in
                ChecklistRow(
                    trophy.isHidden && !trophy.isEarned && !showsHiddenTrophies ? String(localized: "trophy.hidden.title") : trophy.name,
                    isChecked: session.isGoalDone(trophy.trophyId),
                    tint: trophy.type.color,
                    accessorySystemImage: trophy.isEarned ? "trophy.fill" : nil,
                    accessoryLabel: trophy.isEarned ? String(localized: "session.goal.earned") : nil
                ) {
                    app.sessions.toggleGoal(trophy.trophyId)
                }
            }
            UniversalRow(
                goals.isEmpty ? String(localized: "session.goals.choose") : String(localized: "session.goals.change"),
                icon: "target",
                accessory: .navigation {
                    GoalPicker(gameId: session.gameId, initial: Set(session.goalTrophyIds))
                }
            )
            if goals.isEmpty, app.assistant.isConfigured, PlatiAvailability.current.canWrite {
                UniversalRow(
                    isPlanning ? String(localized: "session.goals.plati.working") : String(localized: "session.goals.plati"),
                    icon: "sparkles",
                    accessory: .action {
                        guard sendsData else { return isShowingAISettings = true }
                        guard !isPlanning else { return }
                        isPlanning = true
                        Task {
                            await app.assistant.planSession(session)
                            isPlanning = false
                        }
                    }
                )
                .aiSettings(isPresented: $isShowingAISettings)
            }
        }
    }
}

/// The game's unearned trophies to pick goals from.
struct GoalPicker: View {
    let gameId: String
    @Environment(AppModel.self) private var app
    @AppStorage(DisplaySettings.hiddenTrophiesKey) private var showsHiddenTrophies = false
    @State private var selection: Set<Int>

    init(gameId: String, initial: Set<Int>) {
        self.gameId = gameId
        _selection = State(initialValue: initial)
    }

    var body: some View {
        let trophies = ((try? app.store.game(gameId))?.trophies ?? [])
            .filter { !$0.isEarned }
            .sorted(by: TrophySort.type.areInIncreasingOrder)
        SearchablePicker(
            trophies.map { trophy in
                SearchablePickerOption(
                    trophy.isHidden && !showsHiddenTrophies ? String(localized: "trophy.hidden.title") : trophy.name,
                    value: trophy.trophyId,
                    subtitle: trophy.isHidden && !showsHiddenTrophies ? trophy.type.title : trophy.detail,
                    systemImage: trophy.type.systemImage,
                    iconColor: trophy.type.color
                )
            },
            selection: $selection,
            prompt: String(localized: "session.goals.search")
        )
        .navigationTitle(Text("session.goals.header"))
        .onDisappear {
            let order = trophies.map(\.trophyId)
            app.sessions.setGoals(order.filter { selection.contains($0) })
        }
    }
}

/// What a finished session brought: time, trophies, progress; the note where the person stopped,
/// written here too; Plati's summary, or a button to ask for it.
struct SessionSummaryView: View {
    let session: PlaySessionRecord
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var note = ""
    @State private var openedTrophy: String?
    @State private var isSummarizing = false
    @AppStorage(AIConsent.key) private var sendsData = false
    @State private var isShowingAISettings = false

    private static func span(_ start: Int, _ end: Int) -> String {
        start == end ? PercentText.whole(start) : "\(PercentText.whole(start)) → \(PercentText.whole(end))"
    }

    var body: some View {
        let game = try? app.store.game(session.gameId)
        let trophies = session.earnedTrophyIds.compactMap { id in game?.trophies.first { $0.trophyId == id } }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.xl) {
                    VStack(spacing: AppSpacing.sm) {
                        HeroSymbol(systemImage: trophies.isEmpty ? "flag.checkered" : "trophy.fill", size: 120)
                        Text(verbatim: session.gameName)
                            .font(AppTypography.h3)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)

                    FormSection(header: String(localized: "session.note.header"), footer: String(localized: "session.note.footer")) {
                        FormTextField(
                            text: $note,
                            placeholder: String(localized: "session.note.placeholder"),
                            style: .rowMultiline(min: 2, max: 6)
                        )
                    }

                    StatsStrip(items: [
                        .init(value: PlayTimeText.duration(session.playedSeconds), title: String(localized: "session.summary.time")),
                        .init(value: trophies.count.formatted(), title: CounterLabel.trophies(trophies.count)),
                        .init(
                            value: Self.span(session.startProgress, session.endProgress ?? session.startProgress),
                            title: String(localized: "session.summary.progress")
                        ),
                    ])

                    if let psn = session.psnSeconds, psn > 0 {
                        Text("session.summary.psnTime \(PlayTimeText.duration(psn))")
                            .font(AppTypography.caption)
                            .foregroundStyle(AppColors.Text.secondary)
                    }

                    if !trophies.isEmpty {
                        CardList(trophies, layout: .section, onOpen: { openedTrophy = $0.key }) { (trophy: TrophyRecord) in
                            TrophyRow(trophy: trophy, isRevealed: true)
                                .opensScreen(dividerInset: TrophyRow.dividerInset)
                        }
                    }

                    if let summary = session.summary {
                        VStack(alignment: .leading, spacing: AppSpacing.sm) {
                            SectionHeader(String(localized: "session.summary.plati"), systemImage: "sparkles")
                            ArticleBody(Self.blocks(summary: summary, nextSteps: session.nextSteps))
                        }
                    } else if app.assistant.isConfigured, PlatiAvailability.current.canWrite {
                        DSButton(
                            String(localized: "session.summary.ask"),
                            systemImage: "sparkles",
                            appearance: .secondary,
                            fullWidth: true,
                            isLoading: isSummarizing
                        ) {
                            guard sendsData else { return isShowingAISettings = true }
                            isSummarizing = true
                            Task {
                                await app.assistant.summarizeSession(session)
                                isSummarizing = false
                            }
                        }
                        .aiSettings(isPresented: $isShowingAISettings)
                    }
                }
                .screenPadding()
                .readableWidth()
                .padding(.vertical, AppSpacing.lg)
            }
            .background(AppColors.Background.page)
            .navigationTitle(Text("session.summary.title"))
            .navigationDestination(item: $openedTrophy) { key in
                TrophyView(trophyKey: key, opensGame: false)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "session.summary.done")) { dismiss() }
                }
            }
            .onAppear { note = session.note }
            // Saved after a pause in typing, as the running session's.
            .task(id: note) {
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled else { return }
                saveNote()
            }
            .onDisappear { saveNote() }
        }
    }

    private func saveNote() {
        guard note != session.note else { return }
        try? app.store.setNote(note, for: session)
    }

    private static func blocks(summary: String, nextSteps: String?) -> [ArticleBody.Block] {
        var blocks: [ArticleBody.Block] = [.paragraph(summary)]
        if let nextSteps, !nextSteps.isEmpty {
            blocks.append(.note(nextSteps))
        }
        return blocks
    }
}
