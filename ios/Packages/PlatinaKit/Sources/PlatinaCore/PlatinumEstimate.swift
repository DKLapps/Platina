import Foundation

/// How hard and how long a game's platinum is, by Stratege.ru (through Plati's server,
/// docs/assistant.md §10): the library's "quick platinums" order and Plati's advice on what to
/// finish next.
public struct PlatinumEstimate: Sendable, Hashable, Codable {
    /// Out of 10.
    public let difficulty: Double?
    /// The hours the platinum takes, as the guide's summary gives them ("10–15").
    public let hoursMin: Double?
    public let hoursMax: Double?
    /// How long Stratege's players took on average.
    public let averageHours: Double?

    public init(difficulty: Double?, hoursMin: Double?, hoursMax: Double?, averageHours: Double?) {
        self.difficulty = difficulty
        self.hoursMin = hoursMin
        self.hoursMax = hoursMax
        self.averageHours = averageHours
    }

    /// One number for the whole platinum: the middle of the summary's range, else its one end,
    /// else the players' average.
    public var hours: Double? {
        switch (hoursMin, hoursMax) {
        case let (low?, high?) where high >= low: (low + high) / 2
        case let (low?, _): low
        case let (nil, high?): high
        default: averageHours
        }
    }

    public var isEmpty: Bool { difficulty == nil && hours == nil }
}
