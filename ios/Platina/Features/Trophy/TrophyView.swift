import SwiftUI
import SwiftData
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaCore
import PlatinaStore

/// One trophy (docs/domains/screens.md §3.4): its cup in 3D once earned (the icon until
/// then), how rare it is, when it was earned, its progress, PlayStation's Game Help, Plati's tip and the person's note.
struct TrophyView: View {
    @Environment(AppModel.self) private var app
    @Query private var trophies: [TrophyRecord]
    @State private var note = ""
    /// The note as last saved: typing saves after a pause, not on every key.
    @State private var savedNote = ""

    init(trophyKey: String) {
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
                                Text(verbatim: game.name)
                                    .font(AppTypography.caption)
                                    .foregroundStyle(AppColors.Text.tertiary)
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

                        if let earnedAt = trophy.earnedAt {
                            StatusBanner(
                                String(localized: "trophy.earnedOn \(earnedAt.formatted(date: .long, time: .shortened))"),
                                status: .positive,
                                systemImage: "checkmark.seal.fill"
                            )
                        }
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
        .task { ProductAnalytics.shared.capture(.trophyOpened) }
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
                value: "\(rate.formatted(.number.precision(.fractionLength(1))))%",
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

/// An earned trophy's cup in its metal: a finger turns it, a tap spins it. Until then, its icon in grey.
private struct TrophyHero: View {
    let trophy: TrophyRecord

    private static let cupSize: CGFloat = 200
    private static let iconSize: CGFloat = 180

    var body: some View {
        if trophy.isEarned {
            TrophyCup(systemImage: TrophyCupStyle.symbol, tier: trophy.type.tier, size: Self.cupSize)
                // The room for the glow round the cup overlaps the page's own spacing.
                .padding(.vertical, -AppSpacing.xl)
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
                Text(verbatim: "\(progress.current)/\(progress.target)")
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
