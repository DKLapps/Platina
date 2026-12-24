import Foundation

/// What Plati puts on by itself (docs/domains/screens.md §3.6): the crown for a day after a
/// platinum, a party hat at New Year, a taqiya for Nauryz; any other day nothing. The same
/// holidays as Ten's in Tenra.
public enum PlatiOutfit: String, Sendable, CaseIterable {
    case crown, partyHat, taqiya

    /// How long the crown stays on after a platinum.
    public static let crownTime: TimeInterval = 24 * 3600

    /// The outfit at `date`; the person's own platinum comes before a holiday.
    public static func at(
        _ date: Date,
        lastPlatinum: Date?,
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
        default: return nil
        }
    }
}
