import SwiftUI
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaCore
import PlatinaStore

/// A game in the library: its cover, name, progress, what is left in words, the plan and the time
/// played. The counts by metal are on the game's screen: four of them did not fit a row.
struct GameRow: View {
    let game: GameRecord
    let status: GamePlanStatus
    /// The platinum's hours still to play, when the list is ordered by them.
    var hoursLeft: Double?
    /// Off where the card around the row says what is left itself (the Path).
    var showsLeft = true

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            // The largest type takes the row's whole width; the ring goes under it, the percent
            // beside the ring.
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                summary
                HStack(spacing: AppSpacing.sm) {
                    GameProgressRing(game: game, showsPercent: false)
                    Text(verbatim: PercentText.whole(game.progress))
                        .font(AppTypography.caption)
                        .monospacedDigit()
                        .foregroundStyle(AppColors.Text.secondary)
                        .accessibilityHidden(true)
                }
            }
        } else {
            HStack(alignment: .center, spacing: AppSpacing.md) {
                summary
                GameProgressRing(game: game)
            }
        }
    }

    private var summary: some View {
        ThumbnailRow(title: game.name) {
            RemotePhoto(key: "game-\(game.id)", url: game.iconURL)
                .accessibilityHidden(true)
        } details: {
            // No line limit: what does not fit goes on to the next line, whole.
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                if showsLeft {
                    MetaLine([TrophiesLeftText.row(game)])
                }
                MetaLine(meta)
            }
            // A narrow column of an iPad cut "35 trophies to the platinum" after its first digit.
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var meta: [MetaItem] {
        var items: [MetaItem] = []
        if let hoursLeft {
            items.append(.label(String(localized: "estimate.hoursLeft \(Self.hours(hoursLeft))"), systemImage: "hourglass"))
        }
        if game.isPS4 {
            items.append(.text(String(localized: "game.platform.ps4")))
        }
        if status != .none {
            items.append(.label(status.title, systemImage: status.systemImage))
        }
        if let seconds = game.playSeconds, seconds > 0 {
            items.append(.label(PlayTimeText.counter(seconds), systemImage: "clock"))
        } else {
            items.append(.text(Formatting.relativeTime(game.lastUpdated)))
        }
        return items
    }

    /// Whole hours, at least one: "≈ 1 ч" for a platinum minutes away.
    static func hours(_ value: Double) -> Int { max(1, Int(value.rounded())) }
}

/// The game's progress in a ring with the percent inside; platinum-coloured once it has the
/// platinum.
struct GameProgressRing: View {
    let progress: Int
    let isPlatinum: Bool
    let size: CGFloat
    /// Off where the percent stands beside the ring.
    let showsPercent: Bool

    init(game: GameRecord, size: CGFloat = AppIconSize.Tile.sm, showsPercent: Bool = true) {
        self.init(progress: game.progress, isPlatinum: game.isPlatinumEarned, size: size, showsPercent: showsPercent)
    }

    /// Someone else's progress in a game: a friend's.
    init(progress: Int, isPlatinum: Bool, size: CGFloat = AppIconSize.Tile.sm, showsPercent: Bool = true) {
        self.progress = progress
        self.isPlatinum = isPlatinum
        self.size = size
        self.showsPercent = showsPercent
    }

    var body: some View {
        ProgressRing(
            progress: Double(progress) / 100,
            size: size,
            lineWidth: 4,
            overrideColor: isPlatinum ? TrophyType.platinum.color : nil,
            accessibilityLabel: String(localized: "game.progress \(PercentText.whole(progress))"),
            // Rows of a list: each one that scrolls into sight would sweep from zero again.
            animatesOnAppear: false,
            showsTrack: true
        )
        .overlay {
            if showsPercent {
                // The ring does not grow with the text, so its number stops growing too and
                // shrinks to stay whole.
                Text(verbatim: PercentText.whole(progress))
                    .font(AppTypography.caption2)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .foregroundStyle(AppColors.Text.secondary)
                    .padding(.horizontal, AppSpacing.xs)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// "🏆 1/1 · 12/21 · 2/4 · 22/31": what is earned of each trophy type, platinum first.
struct TrophyCountsLine: View {
    let earned: TrophyCounts
    let defined: TrophyCounts

    var body: some View {
        HStack(spacing: AppSpacing.sm) {
            ForEach(TrophyType.allCases.filter { defined[$0] > 0 }, id: \.self) { type in
                HStack(spacing: AppSpacing.xxs) {
                    Icon(type.systemImage, size: AppIconSize.sm)
                    Text(verbatim: "\(earned[type])/\(defined[type])")
                        .monospacedDigit()
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("trophy.counts.accessibility \(type.title) \(earned[type]) \(defined[type])"))
            }
        }
        .lineLimit(1)
    }
}

/// The sync's state while it matters: games still loading, PSN asking to wait, a failure.
struct SyncStatusBanner: View {
    @Environment(AppModel.self) private var app

    /// A sync shows its progress when it loads this many games or more (the first one, a long
    /// absence). An everyday one loads a game or two in a few seconds: a banner for it would
    /// push the page down and back up under the person's finger.
    private static let progressShownFrom = 5

    /// Which banner is up: what the animation follows, so the count changing in it does not.
    private enum Kind: Equatable { case none, progress, failure, pending }

    private var kind: Kind {
        switch app.sync.status {
        case .syncing(_, let total) where total >= Self.progressShownFrom: .progress
        case .failed(let error) where error != .sessionExpired && error != .notSignedIn: .failure
        case .idle where app.sync.pendingGames > 0: .pending
        default: .none
        }
    }

    var body: some View {
        Group {
            switch app.sync.status {
            case .syncing(let done, let total) where total >= Self.progressShownFrom:
                StatusBanner(String(localized: "sync.progress \(done) \(total)"), status: .info, systemImage: "arrow.triangle.2.circlepath")
            case .failed(let error) where error != .sessionExpired && error != .notSignedIn:
                StatusBanner(error.userMessage, status: .warning) {
                    Task { await app.sync.sync(force: true) }
                }
            case .idle where app.sync.pendingGames > 0:
                StatusBanner(String(localized: "sync.pending \(app.sync.pendingGames)"), status: .neutral) {
                    Task { await app.sync.sync(force: true) }
                }
            default:
                EmptyView()
            }
        }
        .animation(AppAnimation.gentleSpring, value: kind)
    }
}
