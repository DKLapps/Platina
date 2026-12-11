import Foundation

/// "Want the platinum" (docs/domains/screens.md §3.2): store games the person means to play, with
/// what Stratege says the platinum takes. The record lives in PlatinaStore; the order lives here,
/// so it is tested on Linux too.
public struct WishlistItem: Sendable, Hashable, Identifiable {
    public init(id: String, name: String, addedAt: Date, estimate: PlatinumEstimate) {
        self.id = id
        self.name = name
        self.addedAt = addedAt
        self.estimate = estimate
    }

    /// The store's concept id.
    public let id: String
    public let name: String
    public let addedAt: Date
    public let estimate: PlatinumEstimate
}

/// What a platinum takes, from Stratege: its difficulty out of 10 and its hours.
public struct PlatinumEstimate: Sendable, Hashable {
    public init(difficulty: Double? = nil, hoursMin: Double? = nil, hoursMax: Double? = nil, averageHours: Double? = nil) {
        self.difficulty = difficulty
        self.hoursMin = hoursMin
        self.hoursMax = hoursMax
        self.averageHours = averageHours
    }

    public let difficulty: Double?
    /// The guide's range ("10–15 hours"); either end may be missing.
    public let hoursMin: Double?
    public let hoursMax: Double?
    /// The players' average time to the platinum: when the guide gives no hours.
    public let averageHours: Double?

    public var isEmpty: Bool { difficulty == nil && hours == nil }

    /// One number for ordering: the guide's lower end, else the players' average, else the
    /// guide's upper end.
    public var hours: Double? { hoursMin ?? averageHours ?? hoursMax }

    /// "10–15", "10+", "≤15", "≈14": the hours as a short text, or nil.
    public var hoursText: String? {
        switch (hoursMin, hoursMax) {
        case let (min?, max?) where max > min: return "\(Int(min))–\(Int(max))"
        case let (min?, _): return "\(Int(min))+"
        case let (nil, max?): return "≤\(Int(max))"
        default: return averageHours.map { "≈\(Int($0.rounded()))" }
        }
    }
}

/// The orders of the list.
public enum WishlistSort: String, CaseIterable, Sendable, Identifiable {
    /// The latest added first.
    case added
    /// The shortest platinum first.
    case fastest
    /// The easiest platinum first.
    case easiest

    public var id: String { rawValue }
}

public extension Array where Element == WishlistItem {
    /// In the order asked; a game without the number goes last, the latest added first among equals.
    func sorted(by sort: WishlistSort) -> [WishlistItem] {
        func byNumber(_ key: (WishlistItem) -> Double?) -> [WishlistItem] {
            sorted { lhs, rhs in
                switch (key(lhs), key(rhs)) {
                case let (left?, right?) where left != right: return left < right
                case (.some, nil): return true
                case (nil, .some): return false
                default: return lhs.addedAt > rhs.addedAt
                }
            }
        }
        switch sort {
        case .added: return self.sorted { $0.addedAt > $1.addedAt }
        case .fastest: return byNumber { $0.estimate.hours }
        case .easiest: return byNumber { $0.estimate.difficulty }
        }
    }
}
