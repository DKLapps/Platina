import SwiftUI
import SwiftData
import DesignTokens
import DesignSupport
import DesignComponents
import PlatinaCore
import PlatinaStore

// The question how hard a platinum was (docs/domains/screens.md §3.9): the same on the platinum's
// moment, in the set of old platinums and on the game's screen.

/// Five levels as one row of buttons, the ends named under them; once one is picked, its name alone,
/// under its own button.
struct DifficultyPicker: View {
    let selection: PlatinumDifficulty?
    let onPick: (PlatinumDifficulty) -> Void

    var body: some View {
        VStack(spacing: AppSpacing.sm) {
            HStack(spacing: AppSpacing.xs) {
                ForEach(PlatinumDifficulty.allCases) { level in
                    DSButton(
                        level.rawValue.formatted(),
                        appearance: selection == level ? .primary : .secondary,
                        role: selection == level ? .normal : .neutral,
                        fullWidth: true
                    ) {
                        onPick(level)
                    }
                    .accessibilityLabel(Text(verbatim: "\(level.rawValue.formatted()), \(level.title)"))
                    .accessibilityAddTraits(selection == level ? .isSelected : [])
                }
            }
            HStack {
                name(.easy)
                Spacer(minLength: AppSpacing.xs)
                name(.brutal)
            }
            .opacity(selection == nil ? 1 : 0)
            .overlay {
                HStack(spacing: AppSpacing.xs) {
                    ForEach(PlatinumDifficulty.allCases) { level in
                        Color.clear
                            .overlay(alignment: level == .easy ? .leading : level == .brutal ? .trailing : .center) {
                                if selection == level { name(level).fixedSize() }
                            }
                    }
                }
            }
            // The buttons say it.
            .accessibilityHidden(true)
        }
    }

    private func name(_ level: PlatinumDifficulty) -> some View {
        Text(verbatim: level.title)
            .font(AppTypography.caption.weight(selection == level ? .semibold : .regular))
            .foregroundStyle(selection == level ? AppColors.Text.primary : AppColors.Text.secondary)
    }
}

/// The levels, the hours to correct, and what the other players say once the person has answered.
struct PlatinumRatingForm: View {
    let game: GameRecord
    let ratings: RatingsService
    let place: ProductEvent.RatingPlace
    var onRated: () -> Void = {}
    /// The person has taken to correcting the hours: the set waits for them.
    var onCorrecting: () -> Void = {}

    @Query private var records: [PlatinumRatingRecord]
    /// The hours to go with the vote; nil where PlayStation's count says something else.
    @State private var hours: Double?
    @State private var isCorrecting = false

    /// On the blurred moment what stands behind changes: the quiet colours are not readable there.
    private var isOverBlur: Bool { place == .moment }

    init(
        game: GameRecord, ratings: RatingsService, place: ProductEvent.RatingPlace,
        onRated: @escaping () -> Void = {}, onCorrecting: @escaping () -> Void = {}
    ) {
        self.game = game
        self.ratings = ratings
        self.place = place
        self.onRated = onRated
        self.onCorrecting = onCorrecting
        let id = game.id
        _records = Query(filter: #Predicate<PlatinumRatingRecord> { $0.gameId == id })
        let voted = (try? game.modelContext?.fetch(FetchDescriptor<PlatinumRatingRecord>(predicate: #Predicate<PlatinumRatingRecord> { $0.gameId == id })))?.first
        _hours = State(initialValue: voted?.difficulty == nil ? ratings.playedHours(game) : voted?.hours)
    }

    private var record: PlatinumRatingRecord? { records.first }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            DifficultyPicker(selection: record?.difficulty) { level in
                let isNew = record?.difficulty == nil
                ratings.rate(level, hours: hours, gameId: game.id)
                if isNew { ProductAnalytics.shared.capture(.ratingGiven(place)) }
                onRated()
            }
            said
            // On the moment PlayStation has often not counted the session yet: no hours there then,
            // they join the vote after a sync (`RatingsService`).
            if hours != nil || place != .moment { hoursRow }
        }
        .animation(AppAnimation.gentleSpring, value: record?.difficultyRaw)
        .animation(AppAnimation.gentleSpring, value: record?.count)
        // Corrected after the vote: sent once the finger rests.
        .task(id: hours) {
            guard isCorrecting, let level = record?.difficulty, record?.hours != hours else { return }
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            ratings.rate(level, hours: hours, gameId: game.id)
        }
        .onChange(of: others) { _, line in
            if let line { AccessibilityAnnouncer.announce(line) }
        }
        // A vote brought from another phone while the question was open.
        .onChange(of: record?.hours) { _, kept in
            if !isCorrecting, let kept { hours = kept }
        }
        .onDisappear {
            guard isCorrecting, let level = record?.difficulty else { return }
            ratings.rate(level, hours: hours, gameId: game.id)
        }
    }

    /// What the others say; the game's screen shows how few they are itself.
    private var others: String? {
        if place == .game, record?.summary?.average == nil { return nil }
        return RatingText.others(record)
    }

    /// Before the answer where it goes, after it what the others say: one place, so nothing moves
    /// under the finger.
    @ViewBuilder
    private var said: some View {
        if let others {
            Text(verbatim: others)
                .font(AppTypography.bodySmall)
                .foregroundStyle(AppColors.Text.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .transition(.opacity)
        } else if record?.difficulty == nil || place != .game {
            Text("rating.private")
                .font(AppTypography.bodySmall)
                .foregroundStyle(isOverBlur ? AppColors.Text.primary : AppColors.Text.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .transition(.opacity)
        }
    }

    // MARK: The hours

    /// Where the correction starts when PlayStation's count does not tell: the others' usual time.
    private var start: Double { record?.summary?.hours?.median.rounded() ?? 20 }

    /// Side by side, or one under the other with a large text.
    private var hoursRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: AppSpacing.md) {
                hoursText.fixedSize()
                Spacer(minLength: 0)
                hoursControl
            }
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                hoursText
                hoursControl
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var hoursText: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xxs) {
            if hours != nil || isCorrecting {
                Text("rating.hours \(Int(hours ?? start))")
                    .font(AppTypography.bodyEmphasis)
                    .monospacedDigit()
                    .foregroundStyle(AppColors.Text.primary)
                Text(verbatim: hoursSource)
                    .font(AppTypography.caption)
                    .foregroundStyle(isOverBlur ? AppColors.Text.primary : AppColors.Text.secondary)
            } else {
                Text("rating.hours.unknown")
                    .font(AppTypography.body)
                    .foregroundStyle(AppColors.Text.primary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var hoursSource: String {
        guard let hours else { return String(localized: "rating.hours.start") }
        return hours == ratings.playedHours(game) ? String(localized: "rating.hours.psn") : String(localized: "rating.hours.own")
    }

    @ViewBuilder
    private var hoursControl: some View {
        if isCorrecting {
            // A start nobody has touched does not go with the vote: `hours` stays nil until a step.
            Stepper {
                Text("rating.hours \(Int(hours ?? start))")
            } onIncrement: {
                hours = PlatinumHours.step(from: hours ?? start, up: true)
            } onDecrement: {
                hours = PlatinumHours.step(from: hours ?? start, up: false)
            }
            .labelsHidden()
            .fixedSize()
        } else {
            DSButton(
                hours == nil ? String(localized: "rating.hours.set") : String(localized: "rating.hours.fix"),
                appearance: .flat, role: isOverBlur ? .neutral : .normal, size: .small
            ) {
                isCorrecting = true
                onCorrecting()
            }
        }
    }
}

/// The question on the platinum's moment, over the blurred app.
struct PlatinumRatingCard: View {
    let game: GameRecord
    let ratings: RatingsService

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            Text("rating.question")
                .font(AppTypography.h4)
                .foregroundStyle(AppColors.Text.primary)
                .accessibilityAddTraits(.isHeader)
            PlatinumRatingForm(game: game, ratings: ratings, place: .moment)
        }
        .padding(AppSpacing.lg)
        .cardStyle()
        // A tap beside a button is not a tap on the scrim, which closes the moment.
        .contentShape(Rectangle())
        .onTapGesture {}
        .task { ProductAnalytics.shared.capture(.ratingShown(.moment)) }
    }
}

extension PlatinumDifficulty {
    var title: String {
        switch self {
        case .easy: String(localized: "rating.level.easy")
        case .mild: String(localized: "rating.level.mild")
        case .medium: String(localized: "rating.level.medium")
        case .hard: String(localized: "rating.level.hard")
        case .brutal: String(localized: "rating.level.brutal")
        }
    }
}

enum RatingText {
    /// "3.6".
    static func average(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)))
    }

    /// What the others say, to someone who has answered: their average, or how many votes there are;
    /// nil before the answer and until the server has said.
    @MainActor
    static func others(_ record: PlatinumRatingRecord?) -> String? {
        guard let record, let own = record.difficulty, record.isSent, let summary = record.summary else { return nil }
        if let average = summary.average(without: own) {
            return String(localized: "rating.others \(PlatinumDifficulty(average: average).title) \(self.average(average))")
        }
        return summary.count <= 1
            ? String(localized: "rating.first")
            : String(localized: "rating.few \(summary.count)")
    }
}
