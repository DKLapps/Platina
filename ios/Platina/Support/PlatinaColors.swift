import SwiftUI
import UIKit
import DesignComponents
import PSNKit
import PlatinaShared

/// The app's own colours. Everything else is DesignKit's tokens.
enum PlatinaColors {
    /// Plasma, #D6006F in light mode and #FF4FA0 in dark (PlatinaPalette). The asset catalog's
    /// AccentColor is the same pair (system chrome reads that one).
    static let accent = PlatinaPalette.accent

    /// The light of each slide of the year's story, on `StoryStage`'s near-black: bright, one hue a
    /// slide. The words on it are white.
    enum Story {
        static let ice = Color(.sRGB, red: 0.35, green: 0.67, blue: 1)
        static let gold = Color(.sRGB, red: 1, green: 0.75, blue: 0.2)
        static let pink = Color(.sRGB, red: 1, green: 0.24, blue: 0.59)
        static let violet = Color(.sRGB, red: 0.59, green: 0.35, blue: 1)
        static let red = Color(.sRGB, red: 0.88, green: 0.24, blue: 0.18)
        static let orange = Color(.sRGB, red: 1, green: 0.47, blue: 0.12)
    }

    /// The person's card on the profile: a dark plum under the accent's light, with white text on it
    /// in both themes.
    enum Card {
        static let top = Color(.sRGB, red: 0.23, green: 0.05, blue: 0.17)
        static let bottom = Color(.sRGB, red: 0.05, green: 0.02, blue: 0.06)
        static let glow = Color(.sRGB, red: 1, green: 0.31, blue: 0.63)
        static let edge = Color(.sRGB, red: 1, green: 0.31, blue: 0.63, opacity: 0.35)
        /// The second line of text: 7:1 at the least on the ground's lightest place it lies on.
        static let quiet = Color.white.opacity(0.75)
    }

    /// A colour deep enough for a picture's white text (`SharePicture`): the hue stays, the
    /// brightness is held.
    static func story(_ color: Color) -> Color {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
            .getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return Color(hue: Double(hue), saturation: Double(saturation), brightness: Double(min(brightness, storyBrightness)))
    }

    private static let storyBrightness: CGFloat = 0.24
}

/// The colours of the four trophy metals (PlatinaPalette, shared with the widgets).
extension TrophyType {
    var color: Color { PlatinaPalette.metal(rawValue) }

    /// PlayStation's own cup of this metal (PlatinaPalette.cup), drawn by DesignKit in place of
    /// a symbol: every `systemImage:` and `Icon` takes it.
    var systemImage: String { PlatinaPalette.cup(rawValue) }

    var title: String {
        switch self {
        case .platinum: String(localized: "trophy.type.platinum")
        case .gold: String(localized: "trophy.type.gold")
        case .silver: String(localized: "trophy.type.silver")
        case .bronze: String(localized: "trophy.type.bronze")
        }
    }
}

extension TrophyType {
    /// The metal alone, under a counter: "Серебряный" broke in the middle of a strip's column.
    var metalTitle: String {
        switch self {
        case .platinum: String(localized: "trophy.metal.platinum")
        case .gold: String(localized: "trophy.metal.gold")
        case .silver: String(localized: "trophy.metal.silver")
        case .bronze: String(localized: "trophy.metal.bronze")
        }
    }
}

extension TrophyRarity {
    var title: String {
        switch self {
        case .ultraRare: String(localized: "trophy.rarity.ultraRare")
        case .veryRare: String(localized: "trophy.rarity.veryRare")
        case .rare: String(localized: "trophy.rarity.rare")
        case .common: String(localized: "trophy.rarity.common")
        }
    }
}

extension PSNError {
    /// What to tell the person.
    var userMessage: String {
        switch self {
        case .notSignedIn, .sessionExpired:
            String(localized: "error.sessionExpired")
        case .invalidNPSSO:
            String(localized: "error.invalidNPSSO")
        case .authorizationFailed:
            String(localized: "error.signInFailed")
        case .rateLimited:
            String(localized: "error.rateLimited")
        case .offline:
            String(localized: "error.offline")
        case .transport:
            String(localized: "error.psnUnreachable")
        case .http, .decoding:
            String(localized: "error.psnUnavailable")
        }
    }
}

extension Error {
    var userMessage: String {
        (self as? PSNError)?.userMessage ?? String(localized: "error.psnUnavailable")
    }
}
