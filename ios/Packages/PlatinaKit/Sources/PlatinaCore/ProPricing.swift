import Foundation

/// What Platina Pro's plans cost against each other, counted from the App Store's own prices.
public enum ProPricing {
    /// How much cheaper the year is than twelve months, in whole percent, rounded down so the
    /// screen never promises more. Nil when the year is not cheaper.
    public static func savingsPercent(yearly: Decimal, monthly: Decimal) -> Int? {
        let twelveMonths = monthly * 12
        guard yearly > 0, twelveMonths > yearly else { return nil }
        var share = (twelveMonths - yearly) / twelveMonths * 100
        var whole = Decimal()
        NSDecimalRound(&whole, &share, 0, .down)
        let percent = NSDecimalNumber(decimal: whole).intValue
        return percent > 0 ? percent : nil
    }
}
