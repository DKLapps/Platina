import Foundation
import WidgetKit
import PSNKit
import PlatinaCore
import PlatinaShared
import PlatinaStore

/// Writes what the home screen widgets show (docs/archive/plans/2026-11-20-stages.md, stage 4) after every sync and
/// session, and asks WidgetKit to redraw them.
@MainActor
enum WidgetSnapshotWriter {
    /// What was written last: a sync that changed nothing the widgets show writes nothing, and
    /// WidgetKit's daily budget of reloads is kept.
    private static var lastWritten: WidgetSnapshot?

    static func write(store: LibraryStore) {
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
            ]
        )
        if let last = lastWritten, last == WidgetSnapshot(
            updatedAt: last.updatedAt, games: snapshot.games, latestTrophy: snapshot.latestTrophy,
            level: snapshot.level, platinums: snapshot.platinums, titles: snapshot.titles
        ) {
            return
        }
        WidgetSnapshotStore.write(snapshot)
        lastWritten = snapshot
        WidgetCenter.shared.reloadAllTimelines()
    }
}
