import Foundation

/// What Plati wears (docs/domains/screens.md §3.6), one thing in each place: what the person chose
/// in its wardrobe and, on its own, the crown for a day after a platinum, a party hat at New Year
/// and a taqiya for Nauryz, as Ten in Tenra does: those take the head, the rest stays as chosen.
/// The names are DesignKit's (`CreatureAccessory`), and the choice is kept by them.
public enum PlatiOutfit: String, Sendable, CaseIterable, Identifiable {
    // In the order of the wardrobe's cards.
    case headphones, beanie, partyHat, topHat, scholarCap, crown, taqiya
    case glasses, sunglasses, sleepMask, starGlasses
    case scarf, bowTie
    case cape
    case piggyBank

    /// Where a thing is worn, in the order of the wardrobe's tabs; DesignKit's places
    /// (`CreatureAccessory.Place`).
    public enum Place: String, Sendable, CaseIterable, Identifiable {
        case head, face, neck, back, beside

        public var id: String { rawValue }
    }

    public var place: Place {
        switch self {
        case .headphones, .beanie, .partyHat, .topHat, .scholarCap, .crown, .taqiya: .head
        case .glasses, .sunglasses, .sleepMask, .starGlasses: .face
        case .scarf, .bowTie: .neck
        case .cape: .back
        case .piggyBank: .beside
        }
    }

    public static func things(in place: Place) -> [PlatiOutfit] {
        allCases.filter { $0.place == place }
    }

    public var id: String { rawValue }

    /// How long the crown stays on after a platinum.
    public static let crownTime: TimeInterval = 24 * 3600

    /// The outfit at `date`: `choice`, with the crown of the person's own platinum on the head, or
    /// a holiday's hat.
    public static func at(
        _ date: Date,
        lastPlatinum: Date?,
        choice: [PlatiOutfit] = [],
        calendar: Calendar = Calendar(identifier: .gregorian)
    ) -> [PlatiOutfit] {
        guard let own = ownHat(date, lastPlatinum: lastPlatinum, calendar: calendar) else { return choice }
        return putting(own, on: own.place, of: choice)
    }

    private static func ownHat(_ date: Date, lastPlatinum: Date?, calendar: Calendar) -> PlatiOutfit? {
        if let lastPlatinum {
            let passed = date.timeIntervalSince(lastPlatinum)
            // A console's clock may run a little ahead of the phone's.
            if passed < crownTime, passed > -3600 { return .crown }
        }
        let parts = calendar.dateComponents([.month, .day], from: date)
        switch (parts.month, parts.day) {
        case (12, 31), (1, 1), (1, 2): return .partyHat
        case (3, 21), (3, 22), (3, 23): return .taqiya
        default: return nil
        }
    }

    // MARK: The choice

    /// The stored choice, raw values joined by commas (one alone until 1.4), one for each place; a
    /// name this version does not know is left out.
    public static func decode(_ stored: String) -> [PlatiOutfit] {
        stored.split(separator: ",").compactMap { PlatiOutfit(rawValue: String($0)) }
            .reduce(into: []) { outfit, thing in outfit = putting(thing, on: thing.place, of: outfit) }
    }

    public static func encode(_ outfit: [PlatiOutfit]) -> String {
        outfit.map(\.rawValue).joined(separator: ",")
    }

    /// `outfit` with `thing`, or nothing, in `place`.
    public static func putting(_ thing: PlatiOutfit?, on place: Place, of outfit: [PlatiOutfit]) -> [PlatiOutfit] {
        outfit.filter { $0.place != place } + [thing].compactMap { $0 }
    }

    // MARK: The wardrobe

    /// What opens an outfit in the wardrobe. All of it counts from the trophies PSN keeps, so
    /// nothing is stored: a new phone opens the same ones.
    public enum Requirement: Sendable, Equatable {
        case open
        case ultraRare
        case gold
        /// Games at 100%.
        case completed(Int)
        case trophies(Int)
        /// Days in a row with a trophy.
        case streak(Int)
        case platinums(Int)
    }

    public var requirement: Requirement {
        switch self {
        case .glasses, .headphones, .beanie, .scarf: .open
        case .sunglasses: .ultraRare
        case .partyHat: .trophies(100)
        case .sleepMask: .streak(7)
        case .crown: .platinums(1)
        case .taqiya: .platinums(5)
        case .bowTie: .gold
        case .topHat: .completed(1)
        case .scholarCap: .completed(5)
        case .piggyBank: .trophies(500)
        case .starGlasses: .streak(30)
        case .cape: .platinums(10)
        }
    }

    /// What the person has earned, as far as the wardrobe counts it.
    public struct Earned: Sendable, Equatable {
        public let trophies: Int
        public let platinums: Int
        public let currentStreak: Int
        public let bestStreak: Int
        public let hasUltraRare: Bool
        public let hasGold: Bool
        public let completed: Int

        public init(
            trophies: Int, platinums: Int, currentStreak: Int, bestStreak: Int, hasUltraRare: Bool,
            hasGold: Bool, completed: Int
        ) {
            self.trophies = trophies
            self.platinums = platinums
            self.currentStreak = currentStreak
            self.bestStreak = bestStreak
            self.hasUltraRare = hasUltraRare
            self.hasGold = hasGold
            self.completed = completed
        }
    }

    public func isOpen(_ earned: Earned) -> Bool {
        switch requirement {
        case .open: true
        case .ultraRare: earned.hasUltraRare
        case .gold: earned.hasGold
        case .completed(let count): earned.completed >= count
        case .trophies(let count): earned.trophies >= count
        case .streak(let days): earned.bestStreak >= days
        case .platinums(let count): earned.platinums >= count
        }
    }

    /// How far a closed outfit is, where there is something to count: "64 of 100". A run of days
    /// counts the one going on now.
    public func progress(_ earned: Earned) -> (done: Int, of: Int)? {
        guard !isOpen(earned) else { return nil }
        switch requirement {
        case .open, .ultraRare, .gold: return nil
        case .completed(let count): return count > 1 ? (earned.completed, count) : nil
        case .trophies(let count): return (earned.trophies, count)
        case .streak(let days): return (earned.currentStreak, days)
        case .platinums(let count): return count > 1 ? (earned.platinums, count) : nil
        }
    }
}
