import SwiftUI
import SwiftData
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaCore
import PlatinaStore

/// One trophy (docs/domains/screens.md §3.4): its cup once earned (the icon until
/// then), how rare it is, when it was earned, its progress, PlayStation's Game Help, Plati's tip and the person's note.
struct TrophyView: View {
    /// The game's name leads to the game. Off where the game is right under this screen, or in a
    /// session's sheet, over which the game could not open its steps.
    let opensGame: Bool
    @Environment(AppModel.self) private var app
    @Query private var trophies: [TrophyRecord]
    @State private var note = ""
    /// The note as last saved: typing saves after a pause, not on every key.
    @State private var savedNote = ""
    @State private var openedGame: String?

    init(trophyKey: String, opensGame: Bool = true) {
        self.opensGame = opensGame
        let key = trophyKey
        _trophies = Query(filter: #Predicate<TrophyRecord> { $0.key == key })
    }

    var body: some View {
        Group {
            if let trophy = trophies.first {
                ScrollView {
                    VStack(spacing: AppSpacing.xl) {
                        TrophyHero(trophy: trophy)
                        VStack(spacing: AppSpacing.sm) {
                            if trophy.isEarned {
                                TrophyIcon(trophy: trophy, size: AppIconSize.Tile.xl, radius: AppRadius.md)
                                    .accessibilityHidden(true)
                            }
                            Text(verbatim: trophy.name)
                                .font(AppTypography.h3)
                                .foregroundStyle(AppColors.Text.primary)
                                .multilineTextAlignment(.center)
                            if !trophy.detail.isEmpty {
                                Text(verbatim: trophy.detail)
                                    .font(AppTypography.body)
                                    .foregroundStyle(AppColors.Text.secondary)
                                    .multilineTextAlignment(.center)
                            }
                            if let game = trophy.game {
                                gameName(game)
                            }
                            if let earnedAt = trophy.earnedAt {
                                Label {
                                    Text("trophy.earnedOn \(earnedAt.formatted(date: .long, time: .shortened))")
                                } icon: {
                                    Icon("checkmark.circle.fill", size: AppIconSize.sm)
                                }
                                .font(AppTypography.caption)
                                .foregroundStyle(AppColors.Status.positiveText)
                            }
                            if let pace = pace(of: trophy) {
                                Label {
                                    Text(verbatim: PlatinumPaceText.line(pace))
                                        .multilineTextAlignment(.center)
                                } icon: {
                                    Icon("clock", size: AppIconSize.sm)
                                }
                                .font(AppTypography.caption)
                                .foregroundStyle(AppColors.Text.secondary)
                            }
                        }

                        StatsStrip(items: facts(of: trophy))

                        GameHelpSection(trophy: trophy)

                        TrophyTipSection(trophy: trophy)

                        if let progress = trophy.progress, !trophy.isEarned {
                            TrophyProgressCard(progress: progress, color: trophy.type.color)
                        }

                        FormSection(header: String(localized: "trophy.note.header")) {
                            FormTextField(
                                text: $note,
                                placeholder: String(localized: "trophy.note.placeholder"),
                                style: .rowMultiline(min: 2, max: 6)
                            )
                        }
                        .onAppear {
                            note = (try? app.store.note(gameId: trophy.gameId, trophyId: trophy.trophyId))?.text ?? ""
                            savedNote = note
                        }
                        // Saved after a pause in typing: each save writes the store and goes to
                        // iCloud, and the game's screen under this one reads again.
                        .task(id: note) {
                            try? await Task.sleep(for: .milliseconds(700))
                            guard !Task.isCancelled else { return }
                            saveNote(for: trophy)
                        }
                        .onDisappear { saveNote(for: trophy) }
                    }
                    .screenPadding()
                    .readableWidth()
                    .padding(.vertical, AppSpacing.xl)
                }
            } else {
                EmptyState(icon: "trophy", title: String(localized: "trophy.missing"))
                    .screenPadding()
            }
        }
        .background(AppColors.Background.page)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $openedGame) { gameId in
            GameView(gameId: gameId)
        }
        .countsOpening(.trophyOpened, id: trophies.first?.key)
    }

    /// The game under the trophy's name: a tap opens it.
    @ViewBuilder
    private func gameName(_ game: GameRecord) -> some View {
        if opensGame {
            Button {
                openedGame = game.id
            } label: {
                HStack(spacing: AppSpacing.xs) {
                    Text(verbatim: game.name)
                        .font(AppTypography.bodySmall.weight(.semibold))
                        .multilineTextAlignment(.center)
                    Icon("chevron.forward", size: AppIconSize.xs)
                }
                .foregroundStyle(AppColors.Text.action)
                .tapTarget()
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("path.game.open"))
        } else {
            Text(verbatim: game.name)
                .font(AppTypography.caption)
                .foregroundStyle(AppColors.Text.secondary)
        }
    }

    /// A platinum's hours against its guide: the stored guide's range, else Stratege's average.
    private func pace(of trophy: TrophyRecord) -> PlatinumPace? {
        guard trophy.type == .platinum, trophy.isEarned else { return nil }
        let guide = app.assistant.guides.guide(for: trophy.gameId)
        return PlatinumPace.make(
            playTime: trophy.game?.playSeconds,
            guideMin: guide?.summary.hoursMin,
            guideMax: guide?.summary.hoursMax,
            averageHours: guide?.stratege?.averagePlatinumHours
        )
    }

    private func saveNote(for trophy: TrophyRecord) {
        guard note != savedNote else { return }
        try? app.store.setNote(note, gameId: trophy.gameId, trophyId: trophy.trophyId)
        savedNote = note
    }

    private func facts(of trophy: TrophyRecord) -> [StatsStrip.Item] {
        var items: [StatsStrip.Item] = [.init(value: trophy.type.title, title: String(localized: "trophy.fact.type"))]
        if let rate = trophy.earnedRate {
            // The one place on the screen the share of players is explained; the rarity beside it
            // is PlayStation's tier of the same share, which the tip names.
            items.append(.init(
                value: PercentText.share(rate),
                title: String(localized: "trophy.fact.rate"),
                info: TrophyMeta.rateInfoMessage,
                infoTitle: TrophyMeta.rateInfoTitle
            ))
        }
        if let rarity = trophy.rarity {
            items.append(.init(value: rarity.title, title: String(localized: "trophy.fact.rarity")))
        }
        return items
    }
}

/// An earned trophy's cup in its metal. Until then, its icon in grey.
private struct TrophyHero: View {
    let trophy: TrophyRecord

    private static let iconSize: CGFloat = 180

    var body: some View {
        if trophy.isEarned {
            TrophyCupPicture(type: trophy.type)
                .padding(.vertical, AppSpacing.lg)
        } else {
            TrophyIcon(trophy: trophy, size: Self.iconSize, radius: AppRadius.xl)
                .saturation(0)
                .opacity(0.7)
                .accessibilityLabel(Text(verbatim: trophy.name))
        }
    }
}

/// The trophy's own picture from PlayStation.
private struct TrophyIcon: View {
    let trophy: TrophyRecord
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        RemotePhoto(key: "trophy-\(trophy.key)", url: trophy.iconURL)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// A PS5 trophy that counts towards a target: "37 of 50".
private struct TrophyProgressCard: View {
    let progress: TrophyProgress
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            HStack {
                Text("trophy.progress.title")
                    .font(AppTypography.bodyEmphasis)
                    .foregroundStyle(AppColors.Text.primary)
                Spacer()
                Text(verbatim: TrophyMeta.counterText(progress))
                    .font(AppTypography.bodyEmphasis)
                    .monospacedDigit()
                    .foregroundStyle(AppColors.Text.secondary)
            }
            LinearProgressBar(value: progress.fraction, color: color)
            if let updatedAt = progress.updatedAt {
                RelativeTime(updatedAt)
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.Text.secondary)
            }
        }
        .padding(AppSpacing.lg)
        .cardStyle()
    }
}
