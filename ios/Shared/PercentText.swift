import Foundation

/// A percent the way the language writes it: "55%" in English, "55 %" in Russian. Every percent of
/// the app and its widgets comes from here, so one screen never writes it two ways.
enum PercentText {
    /// Whole percent, as PSN counts a game's progress.
    static func whole(_ percent: Int) -> String {
        percent.formatted(.percent)
    }

    /// A share of players in percent ("2.1%"), with `digits` after the point.
    static func share(_ percent: Double, digits: ClosedRange<Int> = 1...1) -> String {
        (percent / 100).formatted(.percent.precision(.fractionLength(digits)))
    }
}
