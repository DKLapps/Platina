import SwiftUI
import SwiftData
import DesignComponents
import PlatinaCore
import PlatinaStore

/// Plati, dressed for the day (`PlatiOutfit`): every screen draws it through this view, so the
/// crown of a new platinum, the holidays' hats and the wardrobe's choice show everywhere at once.
struct PlatiCreature: View {
    let mood: ParticleCreature.Mood
    var style: ParticleCreature.Style = .hero
    var isInteractive = false

    /// The wardrobe's choice, a thing for each place (`PlatiOutfit.encode`); "" for nothing.
    static let choiceKey = "plati.outfit"

    @AppStorage(PlatiCreature.choiceKey) private var choice = ""
    @Query(PlatiQueries.latestPlatinum) private var platinums: [TrophyRecord]

    var body: some View {
        ParticleCreature(mood: mood, style: style, isInteractive: isInteractive, accessories: outfit.map(\.accessory))
    }

    private var outfit: [PlatiOutfit] {
        ScreenshotDemo.screen?.outfit ?? PlatiOutfit.at(
            .now,
            lastPlatinum: platinums.first?.earnedAt,
            choice: PlatiOutfit.decode(choice)
        )
    }
}

extension PlatiOutfit {
    var accessory: CreatureAccessory {
        switch self {
        case .glasses: .glasses
        case .headphones: .headphones
        case .beanie: .beanie
        case .sunglasses: .sunglasses
        case .partyHat: .partyHat
        case .sleepMask: .sleepMask
        case .crown: .crown
        case .taqiya: .taqiya
        case .topHat: .topHat
        case .scholarCap: .scholarCap
        case .starGlasses: .starGlasses
        case .scarf: .scarf
        case .bowTie: .bowTie
        case .cape: .cape
        case .piggyBank: .piggyBank
        }
    }
}

/// Outside the view, as `PathQueries` are.
private enum PlatiQueries {
    static var latestPlatinum: FetchDescriptor<TrophyRecord> {
        var descriptor = FetchDescriptor<TrophyRecord>(
            predicate: #Predicate { $0.isEarned == true && $0.typeRaw == "platinum" },
            sortBy: [SortDescriptor(\.earnedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return descriptor
    }
}
