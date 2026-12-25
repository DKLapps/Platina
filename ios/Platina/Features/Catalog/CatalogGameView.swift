import SwiftUI
import SwiftData
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaShared
import PlatinaAssistant
import PlatinaStore

/// A store game the person has not played (docs/domains/screens.md §3.2): what helps decide
/// whether to play it. Its art and consoles, "Want the platinum" (the person's list of games to
/// play), the platinum's numbers from Stratege (difficulty, hours, how many players got it),
/// Plati's guide on a tap, and every trophy with its rarity. A game the person turns out to have
/// opens as their own.
struct CatalogGameView: View {
    let game: CatalogGame

    @Environment(AppModel.self) private var app
    @State private var revealedHidden: Set<Int> = []
    @Query private var wishes: [WishlistRecord]

    private var isWished: Bool { wishes.contains { $0.conceptId == game.id } }

    var body: some View {
        Group {
            if case .loaded(let details) = app.catalog.detailState(for: game),
               let lookup = details.lookup,
               let owned = app.catalog.ownedGameId(listId: lookup.npCommunicationId) {
                GameView(gameId: owned)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: AppSpacing.xl) {
                        header
                            .heroBackground(clearHeight: Self.artRoom) {
                                RemotePhoto(pageArt)
                            }
                        content
                            .screenPadding()
                            .readableWidth()
                            .padding(.bottom, AppSpacing.xxl)
                    }
                }
                .heroScrollEdge()
                // As a game's own screen: the page in the picture's colour.
                .pageColour(of: pageArt)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task(id: game.id) { await app.catalog.load(game) }
        // A game on the list keeps the platinum's numbers its card read last.
        .onChange(of: app.catalog.detailState(for: game), initial: true) { _, state in
            guard isWished, case .loaded(let details) = state, let lookup = details.lookup else { return }
            try? app.store.updateWish(game.id, lookup: lookup)
        }
    }

    /// Puts the game on "Want the platinum" or takes it off.
    private func toggleWish() {
        if isWished {
            try? app.store.removeWishes([game.id])
            AccessibilityAnnouncer.announce(String(localized: "wishlist.removed"))
        } else {
            var lookup: CatalogLookup?
            if case .loaded(let details) = app.catalog.detailState(for: game) { lookup = details.lookup }
            try? app.store.addWish(game, lookup: lookup)
            AccessibilityAnnouncer.announce(String(localized: "wishlist.added"))
        }
    }

    /// The art's own room under the bars.
    private static let artRoom = AppSpacing.xxxl * 8

    private var pageArt: GameArt {
        let icon = "game-store-\(game.id)"
        if let layers = game.heroLayers {
            return GameArt(key: "game-backdrop-store-\(game.id)", url: layers.backdrop, placeholderKey: icon)
        }
        if let url = game.keyArtURL {
            return GameArt(key: "game-art-store-\(game.id)", url: url, placeholderKey: icon)
        }
        return GameArt(key: icon, url: game.coverURL)
    }

    private var header: some View {
        VStack(spacing: AppSpacing.sm) {
            Text(verbatim: game.name)
                .font(AppTypography.h1)
                .foregroundStyle(AppColors.Text.primary)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: game.platforms.joined(separator: " · "))
                .font(AppTypography.caption)
                .foregroundStyle(AppColors.Text.secondary)
            DSButton(
                String(localized: isWished ? "wishlist.button.on" : "wishlist.button.off"),
                systemImage: isWished ? "star.fill" : "star",
                appearance: isWished ? .secondary : .primary,
                size: .small
            ) {
                toggleWish()
            }
            .padding(.top, AppSpacing.xs)
        }
        .frame(maxWidth: .infinity, minHeight: Self.artRoom, alignment: .bottom)
        .screenPadding()
        .readableWidth()
    }

    @ViewBuilder
    private var content: some View {
        switch app.catalog.detailState(for: game) {
        case .loading:
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                CardListSkeleton(layout: .section, count: 2)
                CardListSkeleton(layout: .section, count: 6)
            }
        case .failed(let message):
            EmptyState(
                icon: "wifi.exclamationmark",
                title: String(localized: "catalog.game.error.title"),
                description: message,
                actionTitle: String(localized: "common.retry"),
                action: { Task { await app.catalog.load(game, retry: true) } },
                style: .error
            )
        case .loaded(let details):
            if let lookup = details.lookup, !details.trophies.isEmpty {
                VStack(alignment: .leading, spacing: AppSpacing.xl) {
                    CatalogEstimateSection(lookup: lookup, trophies: details.trophies)
                    GuideSection(
                        gameId: lookup.npCommunicationId,
                        trophies: details.trophies.map {
                            GuideTrophy(id: $0.id, name: $0.name, type: $0.type, isHidden: $0.isHidden, isEarned: false)
                        },
                        storeGame: guideGame(lookup: lookup, trophies: details.trophies)
                    )
                    trophies(details, rates: lookup.rates)
                }
            } else {
                EmptyState(
                    icon: "trophy",
                    title: String(localized: "catalog.game.noTrophies.title"),
                    description: String(localized: "catalog.game.noTrophies.message")
                )
            }
        }
    }

    /// What Plati's guide build takes: the game and its trophies from PSN.
    private func guideGame(lookup: CatalogLookup, trophies: [Trophy]) -> GuideRequest.Game {
        GuideRequest.Game(
            npCommunicationId: lookup.npCommunicationId,
            name: game.invariantName,
            platform: lookup.platform,
            trophySetVersion: "01.00",
            trophies: trophies.sorted { $0.id < $1.id }.map {
                GuideRequest.Game.Trophy(id: $0.id, name: $0.name, detail: $0.detail, type: $0.type.rawValue, hidden: $0.isHidden, groupId: $0.groupId)
            }
        )
    }

    /// The trophies by group (the base game, then each DLC), platinum first, rarest first within
    /// a metal.
    @ViewBuilder
    private func trophies(_ details: CatalogService.Details, rates: [Int: Double]) -> some View {
        let byGroup = Dictionary(grouping: details.trophies, by: \.groupId)
        let groupIds = byGroup.keys.sorted { lhs, rhs in
            if (lhs == "default") != (rhs == "default") { return lhs == "default" }
            return lhs < rhs
        }
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            SectionHeader(String(localized: "catalog.game.trophies \(details.trophies.count)"), systemImage: "trophy")
            ForEach(groupIds, id: \.self) { groupId in
                let items = (byGroup[groupId] ?? []).sorted { lhs, rhs in
                    if lhs.type != rhs.type { return lhs.type < rhs.type }
                    return (rates[lhs.id] ?? 100) < (rates[rhs.id] ?? 100)
                }
                VStack(alignment: .leading, spacing: AppSpacing.sm) {
                    if groupIds.count > 1 {
                        let group = details.groups.first { $0.trophyGroupId == groupId }
                        SectionHeader(groupId == "default" ? String(localized: "game.group.base") : (group?.trophyGroupName ?? groupId))
                    }
                    CardList(items, layout: .section) { (trophy: Trophy) in
                        CatalogTrophyRow(
                            trophy: trophy,
                            gameId: details.lookup?.npCommunicationId ?? game.id,
                            rate: rates[trophy.id],
                            isRevealed: revealedHidden.contains(trophy.id),
                            onReveal: { revealedHidden.insert(trophy.id) }
                        )
                    }
                }
            }
        }
    }
}

/// The platinum's numbers before playing: from Stratege's page of the game, with its link.
private struct CatalogEstimateSection: View {
    let lookup: CatalogLookup
    let trophies: [Trophy]
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            SectionHeader(String(localized: "catalog.estimate.header"), systemImage: "gauge.with.dots.needle.50percent")
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                TrophyTotalsLine(counts: counts)
                    .font(AppTypography.bodyEmphasis)
                if !items.isEmpty {
                    StatsStrip(items: items)
                }
                badges
                if let url = lookup.sourceURL {
                    DSButton(String(localized: "catalog.estimate.source"), systemImage: "link", appearance: .flat, size: .small) {
                        openURL(url)
                    }
                }
            }
            .padding(AppSpacing.lg)
            .cardStyle()
        }
    }

    private var counts: TrophyCounts {
        var counts = TrophyCounts()
        for trophy in trophies {
            switch trophy.type {
            case .platinum: counts.platinum += 1
            case .gold: counts.gold += 1
            case .silver: counts.silver += 1
            case .bronze: counts.bronze += 1
            }
        }
        return counts
    }

    private var items: [StatsStrip.Item] {
        var items: [StatsStrip.Item] = []
        let summary = lookup.summary
        if let difficulty = summary?.difficulty {
            items.append(.init(value: "\(difficulty.formatted(.number.precision(.fractionLength(0...1))))/10", title: String(localized: "guide.difficulty")))
        }
        if let hours = hoursText {
            items.append(.init(value: hours.text, title: CounterLabel.hours(hours.count)))
        }
        if let percent = lookup.platinumPercent {
            items.append(.init(
                value: PercentText.share(percent, digits: 0...1),
                title: String(localized: "catalog.estimate.platinumPercent")
            ))
        }
        if let playthroughs = summary?.playthroughs {
            items.append(.init(value: playthroughs.formatted(), title: CounterLabel.playthroughs(playthroughs)))
        }
        return items
    }

    /// "10–15", "10+", else the players' average time to the platinum; and the number the word
    /// "hours" goes with.
    private var hoursText: (text: String, count: Int)? {
        switch (lookup.summary?.hoursMin, lookup.summary?.hoursMax) {
        case let (min?, max?) where max > min: return ("\(Int(min))–\(Int(max))", Int(max))
        case let (min?, _): return ("\(Int(min))+", Int(min))
        case let (nil, max?): return ("≤\(Int(max))", Int(max))
        default: return lookup.averagePlatinumHours.map { ("≈\(Int($0.rounded()))", Int($0.rounded())) }
        }
    }

    @ViewBuilder
    private var badges: some View {
        let summary = lookup.summary
        let online = summary?.onlineTrophies ?? 0
        let missable = summary?.missableTrophies ?? 0
        let glitched = summary?.glitchedTrophies ?? 0
        if online > 0 || missable > 0 || glitched > 0 || summary?.difficultyAffects == true {
            FlowLayout(spacing: AppSpacing.sm) {
                if online > 0 {
                    Badge(String(localized: "guide.online \(online)"), systemImage: "wifi", color: AppColors.Status.info)
                }
                if missable > 0 {
                    Badge(String(localized: "catalog.estimate.missable \(missable)"), systemImage: "exclamationmark.triangle", color: AppColors.Status.warning)
                }
                if glitched > 0 {
                    Badge(String(localized: "guide.glitched \(glitched)"), systemImage: "ladybug", color: AppColors.Status.warning)
                }
                if summary?.difficultyAffects == true {
                    Badge(String(localized: "guide.difficultyAffects"), systemImage: "dial.high", color: AppColors.Status.neutral)
                }
            }
        }
    }
}

/// "🏆 1 · 4 · 12 · 40": how many trophies of each metal a game has, platinum first.
struct TrophyTotalsLine: View {
    let counts: TrophyCounts

    var body: some View {
        HStack(spacing: AppSpacing.md) {
            ForEach(TrophyType.allCases.filter { counts[$0] > 0 }, id: \.self) { type in
                HStack(spacing: AppSpacing.xxs) {
                    Icon(type.systemImage, size: AppIconSize.sm)
                    Text(verbatim: "\(counts[type])")
                        .monospacedDigit()
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("catalog.trophies.accessibility \(type.title) \(counts[type])"))
            }
        }
        .lineLimit(1)
    }
}

/// A store game's trophy: as a row of the person's own game, never earned; a hidden one keeps
/// its name and description under a tap, unless the settings show them.
private struct CatalogTrophyRow: View {
    let trophy: Trophy
    let gameId: String
    let rate: Double?
    let isRevealed: Bool
    let onReveal: () -> Void
    @AppStorage(DisplaySettings.hiddenTrophiesKey) private var showsHiddenTrophies = false

    private var isSpoilerHidden: Bool { trophy.isHidden && !isRevealed && !showsHiddenTrophies }

    var body: some View {
        // A button only while a tap does something: the rest is a list to read.
        if isSpoilerHidden {
            Button(action: onReveal) { row }
                .buttonStyle(.plain)
                .rowDividerInset(TrophyRow.dividerInset)
        } else {
            row
                .accessibilityElement(children: .combine)
                .rowDividerInset(TrophyRow.dividerInset)
        }
    }

    private var row: some View {
        ThumbnailRow(title: isSpoilerHidden ? String(localized: "trophy.hidden.title") : trophy.name) {
            if isSpoilerHidden {
                AchievementMedal(systemImage: PlatinaPalette.hiddenCup, color: trophy.type.color, isEarned: false, size: 64)
            } else {
                RemotePhoto(key: "trophy-row-\(gameId)-\(trophy.id)", url: trophy.iconURL)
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
                MetaLine([TrophyMeta.typeItem(trophy.type)] + (rate.map { [MetaItem.text(TrophyMeta.rateText($0))] } ?? []))
            }
        }
        .padding(.vertical, AppSpacing.md)
        .contentShape(Rectangle())
    }
}
