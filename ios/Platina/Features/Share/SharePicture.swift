import SwiftUI
import UIKit
import DesignTokens
import DesignSupport
import DesignComponents
import PlatinaShared
import PlatinaStore

/// What the shared pictures have in common (a game's, the year's): the game's art at the top in the
/// colour of its cover, the app's icon before its name (docs/domains/screens.md §3.7).
enum SharePicture {
    static let brand = "Platina"
    /// The icon as an image set: an app icon set cannot be read as an image.
    @MainActor static var brandIcon: UIImage? { UIImage(named: "AppIconImage") }

    /// A card with no picture at all: the app's plum, and a cup in the platinum's light.
    @MainActor static var style: ShareCard.Style {
        ShareCard.Style(
            top: PlatinaColors.story(AppColors.accent),
            bottom: ShareCard.Style.standard.bottom,
            accent: PlatinaPalette.platinum,
            brandTypeface: .inter
        )
    }

    /// The pictures of `game`, from the app's cache or the network: its wide art, else its square
    /// cover, else the cup.
    @MainActor
    static func cover(of game: GameRecord?) async -> ShareCard.Cover {
        let cup = UIImage(named: PlatinaPalette.cup("platinum"))
        guard let game else { return await .make(art: nil, picture: nil, standIn: cup) }
        // Taken now: a sync may change the record while the pictures load.
        let art = game.wideArt, square = game.squareCover
        let wide = await photo(art)
        let cover = await ShareCard.Cover.make(art: wide, picture: nil, standIn: cup)
        // Art with a page of its own needs no square cover; a poster only colours one.
        if let wide, wide.size.width > wide.size.height { return cover }
        return await .make(art: wide, picture: await photo(square), standIn: cup)
    }

    /// Longer than this, the picture goes out without the photo.
    private static let patience: Duration = .seconds(6)

    @MainActor
    private static func photo(_ art: GameArt?) async -> UIImage? {
        guard let art, let url = art.url else { return nil }
        if let held = DesignKitPhotoLoader.cached?(art.key) { return held }
        let (answers, answer) = AsyncStream.makeStream(of: UIImage?.self)
        Task {
            answer.yield(await DesignKitPhotoLoader.load(key: art.key, url: url))
            answer.finish()
        }
        Task {
            try? await Task.sleep(for: patience)
            answer.yield(nil)
            answer.finish()
        }
        for await photo in answers { return photo }
        return nil
    }
}

private extension GameRecord {
    /// The game hub's cover, the hero in it and no title on it.
    var wideArt: GameArt? {
        if let artURL { return GameArt(key: "game-art-\(id)", url: artURL) }
        if let backdropURL { return GameArt(key: "game-backdrop-\(id)", url: backdropURL) }
        return nil
    }

    /// The square cover at full size: the lists keep their icon small.
    var squareCover: GameArt {
        if let coverURL { return GameArt(key: "game-cover-\(id)", url: coverURL) }
        return GameArt(key: "game-cover-icon-\(id)", url: iconURL)
    }
}
