import Foundation

/// What Plati wears (docs/domains/screens.md §3.6): on its own the crown for a day after a
/// platinum, a party hat at New Year and a taqiya for Nauryz, as Ten in Tenra does; any other day
/// what the person chose in its wardrobe, or nothing. The names are DesignKit's
/// (`CreatureAccessory`), and the choice is kept by them.
public enum PlatiOutfit: String, Sendable, CaseIterable, Identifiable {
    case glasses, headphones, beanie, sunglasses, partyHat, sleepMask, crown, taqiya

    public var id: String { rawValue }

    /// How long the crown stays on after a platinum.
    public static let crownTime: TimeInterval = 24 * 3600

    /// The outfit at `date`: the person's own platinum first, then a holiday, then `choice`.
    public static func at(
        _ date: Date,
        lastPlatinum: Date?,
        choice: PlatiOutfit? = nil,
        calendar: Calendar = Calendar(identifier: .gregorian)
    ) -> PlatiOutfit? {
        if let lastPlatinum {
            let passed = date.timeIntervalSince(lastPlatinum)
            // A console's clock may run a little ahead of the phone's.
            if passed < crownTime, passed > -3600 { return .crown }
        }
        let parts = calendar.dateComponents([.month, .day], from: date)
        switch (parts.month, parts.day) {
        case (12, 31), (1, 1), (1, 2): return .partyHat
        case (3, 21), (3, 22), (3, 23): return .taqiya
        default: return choice
        }
    }

    // MARK: The wardrobe

    /// What opens an outfit in the wardrobe. All of it counts from the trophies PSN keeps, so
    /// nothing is stored: a new phone opens the same ones.
    public enum Requirement: Sendable, Equatable {
        case open
        case ultraRare
        case trophies(Int)
        /// Days in a row with a trophy.
        case streak(Int)
        case platinums(Int)
    }

    public var requirement: Requirement {
        switch self {
        case .glasses, .headphones, .beanie: .open
        case .sunglasses: .ultraRare
        case .partyHat: .trophies(100)
        case .sleepMask: .streak(7)
        case .crown: .platinums(1)
        case .taqiya: .platinums(5)
        }
    }

    /// What the person has earned, as far as the wardrobe counts it.
    public struct Earned: Sendable, Equatable {
        public let trophies: Int
        public let platinums: Int
        public let currentStreak: Int
        public let bestStreak: Int
        public let hasUltraRare: Bool

        public init(trophies: Int, platinums: Int, currentStreak: Int, bestStreak: Int, hasUltraRare: Bool) {
            self.trophies = trophies
            self.platinums = platinums
            self.currentStreak = currentStreak
            self.bestStreak = bestStreak
            self.hasUltraRare = hasUltraRare
        }
    }

    public func isOpen(_ earned: Earned) -> Bool {
        switch requirement {
        case .open: true
        case .ultraRare: earned.hasUltraRare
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
        case .open, .ultraRare: return nil
        case .trophies(let count): return (earned.trophies, count)
        case .streak(let days): return (earned.currentStreak, days)
        case .platinums(let count): return count > 1 ? (earned.platinums, count) : nil
        }
    }
}
