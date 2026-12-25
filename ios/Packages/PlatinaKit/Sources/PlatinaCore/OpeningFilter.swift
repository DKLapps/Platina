import Foundation

/// One opening of a screen, one event. The library's split view builds a game's screen twice within
/// milliseconds on a phone, and both copies report the opening (TestFlight 1.3 (55), 2026-12-25).
public struct OpeningFilter: Sendable {
    /// Nobody opens two screens of a kind this fast: the push alone takes longer.
    static let twinWindow: TimeInterval = 0.5

    private var last: (event: ProductEvent, at: Date)?

    public init() {}

    /// Whether this opening counts: false for a second copy of the one just reported.
    public mutating func counts(_ event: ProductEvent, at now: Date = .now) -> Bool {
        if let last, last.event == event, abs(now.timeIntervalSince(last.at)) < Self.twinWindow { return false }
        last = (event, now)
        return true
    }
}
