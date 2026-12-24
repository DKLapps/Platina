import SwiftUI
import SwiftData
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaCore
import PlatinaStore

/// Plati's wardrobe, from the hanger in the Plati tab: Plati in everything the person chose, trying
/// on the thing in the middle of the cards under it; the places it is dressed in are tabs over the
/// cards. An open thing is worn once the cards settle on it; a closed one is only tried on and says
/// what opens it (`PlatiOutfit.requirement`): what Plati wore there before stays.
struct PlatiWardrobeView: View {
    @Environment(AppModel.self) private var app
    @Query private var games: [GameRecord]
    @AppStorage(PlatiCreature.choiceKey) private var choice = ""
    @State private var place: PlatiOutfit.Place
    /// The card in the middle, by `Option.id`; it starts on what Plati wears there.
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

    private var options: [Option] {
        [Option(outfit: nil)] + PlatiOutfit.things(in: place).map { Option(outfit: $0) }
    }

    init() {
        let worn = PlatiOutfit.decode(UserDefaults.standard.string(forKey: PlatiCreature.choiceKey) ?? "")
        let demo = ScreenshotDemo.screen?.triesOn
        let place = demo?.place ?? .head
        _place = State(initialValue: place)
        _focused = State(initialValue: Self.id(demo ?? worn.first { $0.place == place }))
    }

    private static func id(_ outfit: PlatiOutfit?) -> String { Option(outfit: outfit).id }

    /// What the person chose, a thing for each place.
    private var chosen: [PlatiOutfit] { PlatiOutfit.decode(choice) }

    private func chosen(in place: PlatiOutfit.Place) -> PlatiOutfit? { chosen.first { $0.place == place } }

    /// The place picked, its row opening on what is worn there.
    private var shownPlace: Binding<PlatiOutfit.Place> {
        Binding {
            place
        } set: { new in
            // Picked a moment ago, not yet worn (the cards wait to settle).
            wear(tryingOn)
            place = new
            focused = Self.id(chosen(in: new))
        }
    }

    private var tryingOn: PlatiOutfit? { options.first { $0.id == focused }?.outfit }

    /// Everything Plati wears, with what is tried on in this place.
    private var outfit: [PlatiOutfit] { PlatiOutfit.putting(tryingOn, on: place, of: chosen) }

    var body: some View {
        ScrollView {
            VStack(spacing: AppSpacing.lg) {
                ParticleCreature(
                    mood: outfit.contains(.sleepMask) ? .asleep : .happy,
                    isInteractive: true,
                    accessories: outfit.map(\.accessory)
                )
                .frame(width: WardrobeMetrics.preview, height: WardrobeMetrics.preview)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)

                SegmentedPicker(
                    title: String(localized: "plati.wardrobe.place"),
                    selection: shownPlace,
                    options: PlatiOutfit.Place.allCases.map { (label: Self.name($0), value: $0) }
                )
                .screenPadding()
                .readableWidth()

                if earned == nil {
                    // Its cards run past the screen's edges, the screen does not grow with them.
                    PickerCarouselSkeleton()
                        .frame(minWidth: 0, maxWidth: .infinity)
                } else {
                    PickerCarousel(
                        items: options,
                        focused: $focused,
                        chosen: Self.id(chosen(in: place)),
                        title: { Self.name($0.outfit) },
                        condition: { condition($0.outfit) }
                    ) { option in
                        ParticleCreature(mood: option.outfit == .sleepMask ? .asleep : .idle, accessory: option.outfit?.accessory)
                    }
                    // A row of its own for each place: it opens on what is worn there.
                    .id(place)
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
        .onDisappear { wear(tryingOn) }
    }

    /// Only an open outfit is worn; a closed one stays a try-on.
    private func wear(_ outfit: PlatiOutfit?) {
        // The demo's pictures keep Plati as each of them asks.
        guard !ScreenshotDemo.isOn, focused != nil, isOpen(outfit) else { return }
        let new = PlatiOutfit.encode(PlatiOutfit.putting(outfit, on: place, of: chosen))
        if chosen(in: place) != outfit { choice = new }
    }

    private func isOpen(_ outfit: PlatiOutfit?) -> Bool {
        guard let outfit else { return true }
        // What Plati already wears stays open, whatever the count says.
        if chosen.contains(outfit) || outfit.requirement == .open { return true }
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
        // Without the trophies the games' own numbers still open the hats, the crown and the piggy bank.
        let trophies = (try? app.store.earnedTrophies()) ?? []
        let stats = StatsCalculator.compute(games: games.map { $0.summary(status: .none) }, trophies: trophies)
        earned = PlatiOutfit.Earned(
            trophies: stats.earned.total,
            platinums: stats.platinumCount,
            currentStreak: stats.currentStreak,
            bestStreak: stats.bestStreak,
            hasUltraRare: (try? app.store.hasUltraRareTrophy()) ?? false,
            hasGold: stats.earned.gold > 0,
            completed: stats.completedCount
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
        case .gold: text = String(localized: "plati.wardrobe.lock.gold")
        case .completed(let count):
            text = count == 1 ? String(localized: "plati.wardrobe.lock.completed") : String(localized: "plati.wardrobe.lock.completed5")
        case .trophies(let count):
            text = count == 100 ? String(localized: "plati.wardrobe.lock.trophies") : String(localized: "plati.wardrobe.lock.trophies500")
        case .streak(let days):
            text = days == 7 ? String(localized: "plati.wardrobe.lock.streak") : String(localized: "plati.wardrobe.lock.streak30")
        case .platinums(let count):
            text = switch count {
            case 1: String(localized: "plati.wardrobe.lock.platinum")
            case 5: String(localized: "plati.wardrobe.lock.platinums")
            default: String(localized: "plati.wardrobe.lock.platinums10")
            }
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
        case .topHat: String(localized: "plati.wardrobe.topHat")
        case .scholarCap: String(localized: "plati.wardrobe.scholarCap")
        case .starGlasses: String(localized: "plati.wardrobe.starGlasses")
        case .scarf: String(localized: "plati.wardrobe.scarf")
        case .bowTie: String(localized: "plati.wardrobe.bowTie")
        case .cape: String(localized: "plati.wardrobe.cape")
        case .piggyBank: String(localized: "plati.wardrobe.piggyBank")
        }
    }

    private static func name(_ place: PlatiOutfit.Place) -> String {
        switch place {
        case .head: String(localized: "plati.wardrobe.place.head")
        case .face: String(localized: "plati.wardrobe.place.face")
        case .neck: String(localized: "plati.wardrobe.place.neck")
        case .back: String(localized: "plati.wardrobe.place.back")
        case .beside: String(localized: "plati.wardrobe.place.beside")
        }
    }
}

private enum WardrobeMetrics {
    /// Plati trying on, above the cards; as Ten's in Tenra.
    static let preview: CGFloat = 200
}
