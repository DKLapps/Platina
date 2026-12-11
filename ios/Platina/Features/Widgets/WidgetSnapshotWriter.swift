import Foundation
import WidgetKit
import PSNKit
import PlatinaCore
import PlatinaShared
import PlatinaStore

/// Writes what the widgets and the Control Center's button show (docs/archive/plans/2026-11-20-stages.md,
/// stage 4; the lock screen's step and session, 1.2) after every sync, session and walkthrough
/// tick, and asks WidgetKit to redraw them.
@MainActor
enum WidgetSnapshotWriter {
    /// What was written last: a sync that changed nothing the widgets show writes nothing, and
    /// WidgetKit's daily budget of reloads is kept.
    private static var lastWritten: WidgetSnapshot?

    static func write(store: LibraryStore, step: WidgetSnapshot.Step?, session: WidgetSnapshot.SessionGame?) {
        guard let games = try? store.games(), let plans = try? store.plans() else { return }
        let chasing = games
            .filter { plans[$0.id] == .chasing && !$0.isCompleted }
            .sorted { $0.progress > $1.progress }
        let close = games
            .filter { plans[$0.id]?.isShelved != true && plans[$0.id] != .chasing }
            .filter { $0.definedPlatinum > 0 && !$0.isPlatinumEarned && $0.progress >= 40 }
            .sorted { $0.progress > $1.progress }
        let shown = Array((chasing + close).prefix(3)).map { game in
            WidgetSnapshot.Game(
                id: game.id,
                name: game.name,
                progress: game.progress,
                hasPlatinum: game.definedPlatinum > 0,
                detail: String(localized: "path.left \(game.defined.total - game.earned.total)")
            )
        }
        let latest = try? store.latestEarnedTrophy()
        let snapshot = WidgetSnapshot(
            updatedAt: Date(),
            games: shown,
            latestTrophy: latest.flatMap { trophy in
                trophy.earnedAt.map { earnedAt in
                    WidgetSnapshot.Trophy(
                        name: trophy.name,
                        gameName: games.first { $0.id == trophy.gameId }?.name ?? "",
                        type: trophy.type.rawValue,
                        earnedAt: earnedAt
                    )
                }
            },
            level: (try? store.profile())?.level,
            platinums: games.filter(\.isPlatinumEarned).count,
            titles: [
                "chase": String(localized: "widget.chase.title"),
                "latest": String(localized: "widget.latest.title"),
                "empty": String(localized: "widget.empty"),
                "level": String(localized: "library.stat.level.short"),
                "platinums": String(localized: "profile.stat.platinums"),
                "step": String(localized: "widget.step.title"),
                "stepEmpty": String(localized: "widget.step.empty"),
                "stepDone": String(localized: "walkthrough.activity.done"),
                "sessionStart": String(localized: "control.session.start"),
                "sessionRunning": String(localized: "control.session.running"),
            ],
            step: step,
            session: session
        )
        if let last = lastWritten, last == snapshot.dated(last.updatedAt) {
            return
        }
        let controlsChanged = lastWritten?.session != snapshot.session || lastWritten?.titles != snapshot.titles
        WidgetSnapshotStore.write(snapshot)
        lastWritten = snapshot
        WidgetCenter.shared.reloadAllTimelines()
        if controlsChanged {
            ControlCenter.shared.reloadAllControls()
        }
    }
}
