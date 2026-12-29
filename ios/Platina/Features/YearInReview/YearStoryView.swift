import SwiftUI
import SwiftData
import DesignTokens
import DesignComponents
import PSNKit
import PlatinaCore
import PlatinaStore

/// The year in review told as stories (docs/domains/screens.md §3.7): the year, its trophies,
/// platinums, best month, rarest trophy, longest game and best streak, a slide each: a lit stage of
/// its own colour (`YearStorySlide`). What the year lacks has no slide. The numbers in full are on
/// `YearInReviewView`.
struct YearStoryView: View {
    let year: Int
    /// Opens the year's numbers from the last slide; `nil`: the story came from there.
    var onDetails: (() -> Void)?

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Query private var games: [GameRecord]
    @Query private var profiles: [ProfileRecord]
    /// Worked out once: a sync must not change the slides under the person.
    @State private var review: YearInReview?
    @State private var isSharing = false

    var body: some View {
        Group {
            if let review {
                let slides = Slide.all(for: review)
                StoryPlayer(
                    count: slides.count,
                    title: String(localized: "year.title \(String(review.year))"),
                    onClose: { dismiss() }
                ) { index in
                    YearStorySlide(slide: slides[index], review: review, onlineId: profiles.first?.onlineId)
                } footer: { index in
                    footer(isLast: index == slides.count - 1)
                }
            } else {
                StoryPlayerSkeleton()
            }
        }
        // A slide does not scroll: the largest accessibility sizes would push its text off it.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .task {
            guard review == nil else { return }
            if let sample = ScreenshotDemo.yearSample { return review = sample }
            ProductAnalytics.shared.capture(.yearReview(.opened))
            guard let trophies = try? app.store.earnedTrophies() else { return dismiss() }
            review = YearInReviewCalculator.compute(year: year, games: games.map(\.yearReview), trophies: trophies)
        }
        .sheet(isPresented: $isSharing) {
            if let review {
                YearShareSheet(review: review, onlineId: profiles.first?.onlineId, games: games)
            }
        }
    }

    private func footer(isLast: Bool) -> some View {
        // Two buttons in a row broke their words at the largest text.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: AppSpacing.sm))
            : AnyLayout(HStackLayout(spacing: AppSpacing.md))
        return layout {
            if isLast, let onDetails {
                DSButton(String(localized: "year.story.details"), appearance: .secondary, fullWidth: true, action: onDetails)
            }
            DSButton(String(localized: "game.share"), systemImage: "square.and.arrow.up", appearance: .secondary, fullWidth: true) {
                isSharing = true
            }
        }
    }

    enum Slide: Hashable {
        case opening, trophies, platinums, bestMonth, rarest, longestGame, streak

        static func all(for review: YearInReview) -> [Slide] {
            var slides: [Slide] = [.opening, .trophies]
            if !review.platinums.isEmpty { slides.append(.platinums) }
            if review.bestMonth != nil { slides.append(.bestMonth) }
            if review.rarest != nil { slides.append(.rarest) }
            if (review.longestGame?.playTime ?? 0) >= 3600 { slides.append(.longestGame) }
            if review.bestStreak > 1 { slides.append(.streak) }
            return slides
        }
    }
}

extension GameRecord {
    /// The game as the year in review counts it.
    var yearReview: YearReviewGame {
        YearReviewGame(id: id, name: name, playTime: playSeconds, firstPlayed: firstPlayed, iconURL: iconURL)
    }
}
