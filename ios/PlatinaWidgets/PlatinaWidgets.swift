import SwiftUI
import WidgetKit
import DesignTokens
import DesignSupport
import PlatinaShared

/// Platina's widget extension: the session's Live Activity (stage 2) and the home screen
/// widgets (stage 4).
@main
struct PlatinaWidgets: WidgetBundle {
    init() {
        DesignKitTheme.accent = PlatinaPalette.accent
        // Phosphor icons, as in PlatinaApp: the extension is its own process.
        DesignKitTheme.symbols = .phosphor
        DesignKitFonts.registerIfNeeded()
    }

    var body: some Widget {
        SessionLiveActivityWidget()
        PlatinumProgressWidget()
        LatestTrophyWidget()
    }
}
