import SwiftUI
import SwiftData
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaCore
import PlatinaStore

/// The year in review told as stories (docs/domains/screens.md §3.7): the year, its trophies,
/// platinums, best month, rarest trophy, longest game and best streak, a slide each. What the year
/// lacks has no slide. The numbers in full are on `YearInReviewView`.
struct YearStoryView: View {
    let year: Int
    /// Opens the year's numbers from the last slide; `nil`: the story came from there.
    var onDetails: (() -> Void)?

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Query private var games: [GameRecord]
    @Query private var profiles: [ProfileRecord]
    /// Worked out once: a sync must not change the slides under the person.
    @State private var review: YearInReview?
    @State private var isSharing = false

    var body: some View {
        Group {
            if let review {
                let slides = Slide.all(for: review)
                StoryPlayer(count: slides.count, onClose: { dismiss() }) { index in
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
            ProductAnalytics.shared.capture(.yearReview(.opened))
            guard let trophies = try? app.store.earnedTrophies() else { return dismiss() }
            review = YearInReviewCalculator.compute(year: year, games: games.map(\.yearReview), trophies: trophies)
        }
        .sheet(isPresented: $isSharing) {
            if let review {
                YearShareSheet(review: review, onlineId: profiles.first?.onlineId)
            }
        }
    }

    private func footer(isLast: Bool) -> some View {
        HStack(spacing: AppSpacing.md) {
            if isLast, let onDetails {
                DSButton(String(localized: "year.story.details"), appearance: .secondary, fullWidth: true, action: onDetails)
            }
            DSButton(String(localized: "game.share"), systemImage: "square.and.arrow.up", fullWidth: true) {
                isSharing = true
            }
        }
    }

    fileprivate enum Slide: Hashable {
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

private struct YearStorySlide: View {
    let slide: YearStoryView.Slide
    let review: YearInReview
    let onlineId: String?

    private static let pictureSize: CGFloat = 140
    private static let shelfCount = 6

    private var title: String { String(localized: "year.title \(String(review.year))") }

    var body: some View {
        switch slide {
        case .opening:
            StorySlide(eyebrow: onlineId, title: title, message: String(localized: "year.story.opening"), tint: PlatinaColors.story(AppColors.accent)) {
                // The best metal of the year.
                TrophyCup(systemImage: TrophyCupStyle.symbol, tier: bestType.tier, isInteractive: false)
            }
        case .trophies:
            StorySlide(
                eyebrow: title,
                title: String(localized: "year.story.trophies"),
                message: String(localized: "year.story.trophies.message \(review.gameCount) \(review.activeDays)"),
                tint: PlatinaColors.story(TrophyType.gold.color)
            ) {
                StoryNumber(value: Double(review.earned.total))
            }
        case .platinums:
            StorySlide(
                eyebrow: title,
                title: String(localized: "year.platinums.header"),
                message: String(localized: "year.story.platinums.message \(review.platinums.count)"),
                tint: PlatinaColors.story(TrophyType.platinum.color)
            ) {
                TrophyShelf(review.platinums.suffix(Self.shelfCount).reversed().map(TrophyShelf.Item.init(platinum:)), style: .cup)
            }
        case .bestMonth:
            if let month = review.bestMonth {
                StorySlide(
                    eyebrow: YearText.month(month.month),
                    title: String(localized: "year.bestMonth.header"),
                    message: String(localized: "profile.months.header"),
                    tint: PlatinaColors.story(AppColors.accent)
                ) {
                    VStack(spacing: AppSpacing.xl) {
                        StoryNumber(value: Double(month.count))
                        MiniBars(
                            values: review.months.map { Double($0.count) },
                            highlighted: review.months.firstIndex(of: month),
                            height: 100
                        )
                        .accessibilityHidden(true)
                    }
                }
            }
        case .rarest:
            if let rarest = review.rarest {
                StorySlide(
                    eyebrow: title,
                    title: String(localized: "year.rarest.header"),
                    message: "\(rarest.gameName) · \(TrophyMeta.rateText(rarest.earnedRate ?? 0))",
                    tint: PlatinaColors.story(rarest.type.color)
                ) {
                    VStack(spacing: AppSpacing.lg) {
                        picture(key: "trophy-row-\(rarest.id)", url: rarest.iconURL)
                        Text(verbatim: rarest.name)
                            .font(AppTypography.h3)
                            .foregroundStyle(AppColors.Text.primaryOnDark)
                            .multilineTextAlignment(.center)
                    }
                }
            }
        case .longestGame:
            if let longest = review.longestGame {
                StorySlide(
                    eyebrow: title,
                    title: String(localized: "year.longest.header"),
                    message: longest.name,
                    tint: PlatinaColors.story(AppColors.Status.info)
                ) {
                    VStack(spacing: AppSpacing.lg) {
                        picture(key: "game-\(longest.id)", url: longest.iconURL)
                        StoryNumber(value: (longest.playTime / 3600).rounded(.down), unit: String(localized: "year.story.hours"))
                    }
                }
            }
        case .streak:
            StorySlide(
                eyebrow: title,
                title: String(localized: "year.story.streak"),
                message: String(localized: "year.story.streak.message"),
                tint: PlatinaColors.story(AppColors.Status.warning)
            ) {
                StoryNumber(value: Double(review.bestStreak))
            }
        }
    }

    private var bestType: TrophyType {
        [TrophyType.platinum, .gold, .silver].first { review.earned[$0] > 0 } ?? .bronze
    }

    private func picture(key: String, url: URL?) -> some View {
        RemotePhoto(key: key, url: url)
            .frame(width: Self.pictureSize, height: Self.pictureSize)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl, style: .continuous))
            .accessibilityHidden(true)
    }
}

extension GameRecord {
    /// The game as the year in review counts it.
    var yearReview: YearReviewGame {
        YearReviewGame(id: id, name: name, playTime: playSeconds, firstPlayed: firstPlayed, iconURL: iconURL)
    }
}
