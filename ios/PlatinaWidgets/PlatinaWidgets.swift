import SwiftUI
import WidgetKit
import DesignTokens
import DesignSupport
import PlatinaShared

/// Platina's widget extension: the session's Live Activity (stage 2), the home screen widgets
/// (stage 4), the lock screen's step and the Control Center's session button (1.2).
@main
struct PlatinaWidgets: WidgetBundle {
    init() {
        DesignKitTheme.accent = PlatinaPalette.accent
        DesignKitTheme.secondaryText = .readable
        // Phosphor icons, as in PlatinaApp: the extension is its own process.
        DesignKitTheme.symbols = .phosphor
        DesignKitFonts.registerIfNeeded()
        // PlayStation's cups, as in PlatinaApp: the extension's own copy of the asset catalog.
        for cup in PlatinaPalette.cups { DesignKitSymbols.images[cup] = .main }
    }

    var body: some Widget {
        SessionLiveActivityWidget()
        PlatinumProgressWidget()
        LatestTrophyWidget()
        CurrentStepWidget()
        SessionControl()
    }
}
