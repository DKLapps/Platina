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

    /// A colour deep enough for the year's stories: DesignKit's `StorySlide` sets white and pale
    /// grey text on an aurora of the tint and its neighbours on the colour wheel, and round gold
    /// those are bright yellow and green. The hue stays; at this brightness the brightest of them
    /// leaves the pale text about 4:1 and the white one over 10:1.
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

/// DesignKit's 3D cups (TrophyCup, TrophyShelf) as the app draws them.
enum TrophyCupStyle {
    /// The symbol on every cup: a real symbol, since a cup's picture cannot be struck on metal.
    static let symbol = "trophy.fill"
}

extension TrophyType {
    /// The metal of its 3D cup.
    var tier: UnlockMedal.Tier {
        switch self {
        case .platinum: .platinum
        case .gold: .gold
        case .silver: .silver
        case .bronze: .bronze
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
