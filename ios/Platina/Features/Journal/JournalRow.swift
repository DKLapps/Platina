import SwiftUI
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaCore
import PlatinaStore

/// A day in a game as a row of the journal (docs/domains/screens.md §3.5): the day, the game and what
/// it brought. In one game's own journal the day is the title.
struct JournalRow: View {
    let day: JournalDay
    /// The game's icon where the rows are of many games.
    let art: GameArt?

    @ScaledMetric(relativeTo: .body) private var dateWidth: CGFloat = 36

    var body: some View {
        HStack(spacing: AppSpacing.md) {
            if let art {
                date
                RemotePhoto(art)
                    .frame(width: AppIconSize.Tile.sm, height: AppIconSize.Tile.sm)
                    .clipShape(.rect(cornerRadius: AppRadius.md))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                Text(verbatim: art == nil ? DayText.short(day.day) : day.gameName)
                    .font(AppTypography.bodyEmphasis)
                    .foregroundStyle(AppColors.Text.primary)
                    .lineLimit(1)
                JournalLine(day: day)
            }
        }
        .padding(.vertical, AppSpacing.md)
        .opensScreen(dividerInset: art == nil ? 0 : dateWidth + AppSpacing.md)
        .accessibilityElement(children: .combine)
    }

    private var date: some View {
        VStack(spacing: 0) {
            Text(day.day, format: .dateTime.day())
                .font(AppTypography.numbers(AppTypography.bodyEmphasis))
                .foregroundStyle(AppColors.Text.primary)
            Text(verbatim: day.day.formatted(.dateTime.month(.abbreviated)))
                .font(AppTypography.caption2)
                .foregroundStyle(AppColors.Text.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(width: dateWidth)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: DayText.short(day.day)))
    }
}

/// What a day brought, in a line: the cups and the trophy's name, or how many; the time played.
struct JournalLine: View {
    let day: JournalDay

    private static let shortest: Double = 60

    var body: some View {
        HStack(spacing: AppSpacing.xs) {
            if !day.trophies.isEmpty {
                HStack(spacing: 0) {
                    ForEach(Array(day.cups().enumerated()), id: \.offset) { cup in
                        Icon(cup.element.systemImage, size: AppIconSize.sm)
                    }
                }
            }
            Text(verbatim: words)
                .lineLimit(1)
        }
        .font(AppTypography.caption)
        .foregroundStyle(AppColors.Text.secondary)
    }

    private var words: String {
        let time = day.seconds >= Self.shortest ? PlayTimeText.duration(day.seconds) : nil
        guard let first = day.trophies.first else {
            return time.map { String(localized: "journal.noTrophies \($0)") } ?? day.note ?? ""
        }
        let count = day.trophies.count
        let trophies = count == 1 ? first.name : "\(count.formatted()) \(CounterLabel.trophies(count))"
        return [trophies, time].compactMap { $0 }.joined(separator: " · ")
    }
}
