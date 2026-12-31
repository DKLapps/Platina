import SwiftUI
import SwiftData
import DesignTokens
import DesignSupport
import DesignComponents
import PlatinaStore

/// A platinum just earned: its game and how many platinums that makes.
struct PlatinumMoment: Equatable {
    let id = UUID()
    let gameId: String
    let gameName: String
    let count: Int
}

extension View {
    /// Shows a new platinum over the whole app, its sheets included (docs/domains/screens.md §3.5):
    /// the cup, the game, the question how hard it was, a picture to share.
    func platinumMoment() -> some View {
        modifier(PlatinumMomentModifier())
    }

    /// The share picture the moment offers, on whichever screen is on top.
    func platinumShareSheet(on host: PlatinumShareHost) -> some View {
        modifier(PlatinumShareModifier(host: host))
    }
}

/// The screen on top once the moment closes: a sheet can only come up over it.
enum PlatinumShareHost {
    case tabs, session, summary, steps
}

private struct PlatinumMomentModifier: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content.task(id: "\(app.platinumMoment?.id.uuidString ?? "none")-\(scenePhase == .active)") {
            guard scenePhase == .active, let moment = app.platinumMoment else { return }
            // Refused while another moment is up: once more a little later.
            while !Task.isCancelled {
                if present(moment) {
                    app.platinumMomentShown()
                    return
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func present(_ moment: PlatinumMoment) -> Bool {
        let title = String(localized: "platinum.moment.title")
        let message = String(localized: "platinum.moment.message \(moment.gameName) \(moment.count)")
        let share = MomentAction(String(localized: "game.share")) {
            app.sharedGame = try? app.store.game(moment.gameId)
        }
        let close = String(localized: "common.close")
        guard app.ratings.isAvailable, let game = try? app.store.game(moment.gameId) else {
            return MomentPresenter.shared.present {
                MomentOverlay(title: title, message: message, celebrates: true, primary: share, dismissTitle: close) {
                    TrophyCupPicture(type: .platinum)
                }
            }
        }
        return MomentPresenter.shared.present {
            MomentOverlay(title: title, message: message, celebrates: true, primary: share, dismissTitle: close) {
                TrophyCupPicture(type: .platinum)
            } reward: {
                PlatinumRatingCard(game: game, ratings: app.ratings)
                    // The moment stands in a window of its own, outside the app's environment.
                    .modelContainer(app.store.container)
            }
        }
    }
}

private struct PlatinumShareModifier: ViewModifier {
    let host: PlatinumShareHost
    @Environment(AppModel.self) private var app

    private var top: PlatinumShareHost {
        if app.stepsGameId != nil { return .steps }
        if app.isShowingSession { return .session }
        return app.endedSession == nil ? .tabs : .summary
    }

    func body(content: Content) -> some View {
        content.sheet(item: Binding {
            top == host ? app.sharedGame : nil
        } set: { game in
            if top == host { app.sharedGame = game }
        }) { game in
            GameShareSheet(game: game)
        }
    }
}
