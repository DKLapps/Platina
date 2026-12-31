import SwiftUI
import SwiftData
import DesignTokens
import DesignSupport
import DesignComponents
import PlatinaCore
import PlatinaStore

/// The old platinums rated in a row (docs/domains/screens.md §3.9): ten at a time, the rarest first.
/// An answer goes on to the next game by itself; "Back" returns to the last one.
struct RatePlatinumsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn
    /// Someone who has been through a set: the profile stops inviting (`RatingInvite`).
    @AppStorage(RatingInvite.doneKey) private var isInviteDone = false

    /// Nil while the votes of another phone are on their way.
    @State private var deck: [PlatinumRatingDeck.Candidate]?
    @State private var index = 0
    @State private var rated: Set<String> = []
    @State private var hasMore = false
    @State private var advancing: Task<Void, Never>?
    /// The person corrects the hours of this game: it waits for "Next".
    @State private var isHeld = false
    /// The game has just changed under the finger: "Don't remember" stands where "Next" was.
    @State private var isSettling = false

    /// Long enough to read what the others say, from the moment it is there.
    private static let pause: Duration = .milliseconds(1400)
    /// How many tenths of a second to wait for the server to say it.
    private static let patience = 16

    private var current: PlatinumRatingDeck.Candidate? {
        guard let deck, deck.indices.contains(index) else { return nil }
        return deck[index]
    }

    var body: some View {
        NavigationStack {
            Group {
                if let deck {
                    if let current, let game = try? app.store.game(current.id) {
                        question(current, game: game, of: deck.count)
                    } else {
                        ending
                    }
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(AppColors.Background.page)
            .navigationTitle(Text("rating.deck.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Label(String(localized: "common.close"), symbol: "xmark")
                    }
                }
            }
        }
        .task(id: index) {
            isSettling = true
            try? await Task.sleep(for: .milliseconds(500))
            // Cancelled: the next game is settling already.
            if !Task.isCancelled { isSettling = false }
        }
        .task {
            await app.ratings.restore()
            deal()
            ProductAnalytics.shared.capture(.ratingShown(.deck))
        }
        .onDisappear {
            advancing?.cancel()
            if !rated.isEmpty { isInviteDone = true }
            ProductAnalytics.shared.capture(.ratingDeckClosed(rated: rated.count))
        }
    }

    // MARK: A game

    private func question(_ candidate: PlatinumRatingDeck.Candidate, game: GameRecord, of count: Int) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                VStack(alignment: .leading, spacing: AppSpacing.sm) {
                    Text("rating.deck.position \(index + 1) \(count)")
                        .font(AppTypography.bodySmall)
                        .foregroundStyle(AppColors.Text.secondary)
                    LinearProgressBar(value: Double(index) / Double(max(count, 1)))
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: AppSpacing.lg) {
                    Color.clear
                        .frame(height: Self.artHeight)
                        .overlay { RemotePhoto(game.flatArt) }
                        .clipShape(.rect(cornerRadius: AppRadius.lg))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                        Text(verbatim: game.name)
                            .font(AppTypography.h3)
                            .foregroundStyle(AppColors.Text.primary)
                            .accessibilityAddTraits(.isHeader)
                        if let rate = candidate.rate {
                            Text("rating.deck.rarity \(PercentText.share(rate, digits: 0...1))")
                                .font(AppTypography.bodySmall)
                                .foregroundStyle(AppColors.Text.secondary)
                        }
                    }
                    Text("rating.question.old")
                        .font(AppTypography.bodyEmphasis)
                        .foregroundStyle(AppColors.Text.primary)
                    PlatinumRatingForm(game: game, ratings: app.ratings, place: .deck) {
                        rated.insert(game.id)
                        advance(from: game.id)
                    } onCorrecting: {
                        isHeld = true
                        advancing?.cancel()
                    }
                    VotesNeededLine(gameId: game.id)
                }
                .padding(AppSpacing.lg)
                .cardStyle()
                // Each game a form of its own: its hours, its vote.
                .id(game.id)
                .transition(.opacity)
            }
            .screenPadding()
            .readableWidth()
            .padding(.vertical, AppSpacing.lg)
        }
        .safeAreaInset(edge: .bottom) {
            PinnedBar {
                HStack(spacing: AppSpacing.sm) {
                    DSButton(String(localized: "rating.deck.back"), appearance: .secondary, role: .neutral, fullWidth: true, isDisabled: index == 0) {
                        go(to: index - 1)
                    }
                    if rated.contains(game.id) {
                        DSButton(String(localized: "rating.deck.next"), fullWidth: true) { go(to: index + 1) }
                    } else {
                        DSButton(String(localized: "rating.deck.skip"), appearance: .secondary, role: .neutral, fullWidth: true, isDisabled: isSettling) {
                            app.ratings.skip(gameId: game.id)
                            go(to: index + 1)
                        }
                    }
                }
            }
        }
    }

    private static let artHeight: CGFloat = 180

    /// The next game by itself; with VoiceOver, or the hours in the middle of a correction, by the button.
    private func advance(from gameId: String) {
        advancing?.cancel()
        guard !isVoiceOverOn, !isHeld else { return }
        let next = index + 1
        advancing = Task {
            for _ in 0..<Self.patience where !Task.isCancelled {
                if let record = try? app.store.rating(gameId), record.isSent { break }
                try? await Task.sleep(for: .milliseconds(100))
            }
            try? await Task.sleep(for: Self.pause)
            guard !Task.isCancelled else { return }
            go(to: next)
        }
    }

    private func go(to next: Int) {
        advancing?.cancel()
        isHeld = false
        let isLast = next >= (deck?.count ?? 0)
        if isLast { hasMore = !app.ratings.deck().isEmpty }
        withAnimation(AppAnimation.gentleSpring) { index = max(0, next) }
    }

    // MARK: The end

    private var ending: some View {
        EmptyState(
            icon: "checkmark.seal",
            title: endingText.title,
            description: endingText.message,
            actionTitle: hasMore ? String(localized: "rating.deck.more") : String(localized: "common.close"),
            action: { if hasMore { deal() } else { dismiss() } }
        )
        .screenPadding()
        .frame(maxHeight: .infinity)
    }

    /// Thanks for the answers; without one, that there are more, or that none are left.
    private var endingText: (title: String, message: String) {
        if !rated.isEmpty { return (String(localized: "rating.deck.done.title"), String(localized: "rating.deck.done.message \(rated.count)")) }
        if hasMore { return (String(localized: "rating.deck.skipped.title"), String(localized: "rating.deck.skipped.message")) }
        return (String(localized: "rating.deck.empty.title"), String(localized: "rating.deck.empty.message"))
    }

    /// The next ten.
    private func deal() {
        let next = app.ratings.deck()
        deck = next
        index = 0
        hasMore = false
        Task { await app.ratings.load(next.map(\.id)) }
    }
}

/// How few votes the game lacks for an average, until the person gives theirs.
private struct VotesNeededLine: View {
    @Query private var records: [PlatinumRatingRecord]

    init(gameId: String) {
        _records = Query(filter: #Predicate<PlatinumRatingRecord> { $0.gameId == gameId })
    }

    var body: some View {
        if let record = records.first, record.difficulty == nil,
           let summary = record.summary, summary.count > 0, summary.votesNeeded > 0 {
            Text("rating.deck.needed \(summary.votesNeeded)")
                .font(AppTypography.bodySmall)
                .foregroundStyle(AppColors.Text.secondary)
        }
    }
}

/// The card that opens the set of old platinums: on the shelf while some are not rated, on the profile
/// until the first set.
struct RatingInvite: View {
    static let doneKey = "ratings.deckDone"
    let onOpen: () -> Void

    var body: some View {
        ProfileCard(
            title: String(localized: "rating.invite.title"),
            detail: String(localized: "rating.invite.detail"),
            action: onOpen
        ) {
            Icon("gauge.with.dots.needle.50percent", size: AppIconSize.lg, tint: .monochrome(AppColors.accent))
                .accessibilityHidden(true)
        }
        .countsOpening(.ratingShown(.invite), id: 0)
    }
}
