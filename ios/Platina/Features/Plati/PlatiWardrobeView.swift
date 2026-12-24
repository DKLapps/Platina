import SwiftUI
import SwiftData
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaCore
import PlatinaStore

/// Plati's wardrobe, from the hanger in the Plati tab: Plati tries on the outfit in the middle of
/// the cards under it. An open one is worn once the cards settle on it; a closed one is only tried
/// on and says what opens it (`PlatiOutfit.requirement`): what Plati wore before stays.
struct PlatiWardrobeView: View {
    @Environment(AppModel.self) private var app
    @Query private var games: [GameRecord]
    @AppStorage(PlatiCreature.choiceKey) private var choice = ""
    /// The card in the middle, by `Option.id`; it starts on what Plati wears.
    @State private var focused: String?
    /// Nil until counted: the cards wait for it, as a skeleton. The first count comes once the
    /// screen is in: nine still pictures of Plati drawn during the push would hold it up.
    @State private var earned: PlatiOutfit.Earned?

    /// An outfit, or none, as a card.
    private struct Option: Identifiable {
        static let none = "none"
        let outfit: PlatiOutfit?
        var id: String { outfit?.rawValue ?? Self.none }
    }

    private let options = [Option(outfit: nil)] + PlatiOutfit.allCases.map { Option(outfit: $0) }

    init() {
        let worn = UserDefaults.standard.string(forKey: PlatiCreature.choiceKey).flatMap(PlatiOutfit.init(rawValue:))
        _focused = State(initialValue: (ScreenshotDemo.screen?.triesOn ?? worn)?.rawValue ?? Option.none)
    }

    private var tryingOn: PlatiOutfit? { focused.flatMap(PlatiOutfit.init(rawValue:)) }

    var body: some View {
        ScrollView {
            VStack(spacing: AppSpacing.lg) {
                ParticleCreature(
                    mood: tryingOn == .sleepMask ? .asleep : .happy,
                    isInteractive: true,
                    accessory: tryingOn?.accessory
                )
                .frame(width: WardrobeMetrics.preview, height: WardrobeMetrics.preview)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)

                if earned == nil {
                    // Its cards run past the screen's edges, the screen does not grow with them.
                    PickerCarouselSkeleton()
                        .frame(minWidth: 0, maxWidth: .infinity)
                } else {
                    PickerCarousel(
                        items: options,
                        focused: $focused,
                        chosen: PlatiOutfit(rawValue: choice)?.rawValue ?? Option.none,
                        title: { Self.name($0.outfit) },
                        condition: { condition($0.outfit) }
                    ) { option in
                        ParticleCreature(mood: option.outfit == .sleepMask ? .asleep : .idle, accessory: option.outfit?.accessory)
                    }
                }

                Text("plati.wardrobe.footer")
                    .font(AppTypography.bodySmall)
                    .foregroundStyle(AppColors.Text.secondary)
                    .multilineTextAlignment(.center)
                    .screenPadding()
                    .readableWidth()
            }
            .padding(.vertical, AppSpacing.lg)
        }
        .background(AppColors.Background.baseAlt)
        .navigationTitle(Text("plati.wardrobe.title"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: earnedKey) {
            if earned == nil { try? await Task.sleep(for: .milliseconds(500)) }
            guard !Task.isCancelled else { return }
            count()
        }
        .onChange(of: focused) { _, _ in HapticManager.selection() }
        // Not on every card that passes the middle: a swipe over to a closed one would leave
        // Plati in the last open one on the way.
        .task(id: focused) {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            wear(tryingOn)
        }
    }

    /// Only an open outfit is worn; a closed one stays a try-on.
    private func wear(_ outfit: PlatiOutfit?) {
        // The demo's pictures keep Plati as each of them asks.
        guard !ScreenshotDemo.isOn, focused != nil, isOpen(outfit) else { return }
        choice = outfit?.rawValue ?? ""
    }

    private func isOpen(_ outfit: PlatiOutfit?) -> Bool {
        guard let outfit else { return true }
        // What Plati already wears stays open, whatever the count says.
        if outfit.rawValue == choice || outfit.requirement == .open { return true }
        return earned.map(outfit.isOpen) ?? false
    }

    // MARK: What is open

    /// A sync brings a game's numbers first and its trophies after: either one counts again.
    private var earnedKey: Int {
        var hasher = Hasher()
        for game in games {
            hasher.combine(game.id)
            hasher.combine(game.earned.total)
            hasher.combine(game.detailsLastUpdated)
        }
        return hasher.finalize()
    }

    private func count() {
        // Without the trophies the games' own numbers still open the hat, the crown and the taqiya.
        let trophies = (try? app.store.earnedTrophies()) ?? []
        let stats = StatsCalculator.compute(games: games.map { $0.summary(status: .none) }, trophies: trophies)
        earned = PlatiOutfit.Earned(
            trophies: stats.earned.total,
            platinums: stats.platinumCount,
            currentStreak: stats.currentStreak,
            bestStreak: stats.bestStreak,
            hasUltraRare: (try? app.store.hasUltraRareTrophy()) ?? false
        )
    }

    // MARK: Texts

    /// What opens a closed outfit and how far it is: "100 trophies · 64 of 100"; nil for an open one.
    private func condition(_ outfit: PlatiOutfit?) -> String? {
        guard let outfit, let earned, !isOpen(outfit) else { return nil }
        let text: String
        switch outfit.requirement {
        case .open: return nil
        case .ultraRare: text = String(localized: "plati.wardrobe.lock.ultraRare")
        case .trophies: text = String(localized: "plati.wardrobe.lock.trophies")
        case .streak: text = String(localized: "plati.wardrobe.lock.streak")
        case .platinums(let count):
            text = count == 1 ? String(localized: "plati.wardrobe.lock.platinum") : String(localized: "plati.wardrobe.lock.platinums")
        }
        guard let progress = outfit.progress(earned) else { return text }
        return text + " · " + String(localized: "plati.wardrobe.progress \(progress.done) \(progress.of)")
    }

    private static func name(_ outfit: PlatiOutfit?) -> String {
        switch outfit {
        case .none: String(localized: "plati.wardrobe.none")
        case .glasses: String(localized: "plati.wardrobe.glasses")
        case .headphones: String(localized: "plati.wardrobe.headphones")
        case .beanie: String(localized: "plati.wardrobe.beanie")
        case .sunglasses: String(localized: "plati.wardrobe.sunglasses")
        case .partyHat: String(localized: "plati.wardrobe.partyHat")
        case .sleepMask: String(localized: "plati.wardrobe.sleepMask")
        case .crown: String(localized: "plati.wardrobe.crown")
        case .taqiya: String(localized: "plati.wardrobe.taqiya")
        }
    }
}

private enum WardrobeMetrics {
    /// Plati trying on, above the cards; as Ten's in Tenra.
    static let preview: CGFloat = 200
}
