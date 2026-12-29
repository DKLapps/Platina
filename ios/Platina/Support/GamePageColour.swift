import SwiftUI
import DesignTokens
import DesignSupport
import DesignComponents
import PlatinaStore

/// A game's picture by the key `RemotePhoto` keeps it under.
struct GameArt: Hashable {
    let key: String
    let url: URL?
    /// The game's icon, seen in a list already: it stands in, blurred, until the picture is here.
    var placeholderKey: String?
}

extension GameRecord {
    /// The picture under the header of the game's screen, and the one its page takes its colour
    /// from. Where the store has the game hub's cover in two layers, its backdrop (the hero
    /// character stands in front of it, whole). Else the hub's cover itself (without the title, as
    /// the console lays the logo over it), else the game list's cover, else the trophy list's icon,
    /// until the game list has been read.
    var pageArt: GameArt {
        if let backdropURL, characterURL != nil { return art("backdrop", backdropURL) }
        return flatArt
    }

    /// The game's cover as one picture, its hero in it: the steps' pages.
    var flatArt: GameArt {
        if let artURL { return art("art", artURL) }
        if let backdropURL { return art("backdrop", backdropURL) }
        if let coverURL { return art("cover", coverURL) }
        return GameArt(key: "game-\(id)", url: iconURL)
    }

    /// The game's square cover on a tile: the game list's, else the trophy list's icon.
    var tileArt: GameArt {
        if let coverURL { return art("cover", coverURL) }
        return GameArt(key: "game-\(id)", url: iconURL)
    }

    private func art(_ kind: String, _ url: URL) -> GameArt {
        GameArt(key: "game-\(kind)-\(id)", url: url, placeholderKey: "game-\(id)")
    }
}

extension RemotePhoto {
    init(_ art: GameArt) {
        self.init(key: art.key, url: art.url, placeholderKey: art.placeholderKey)
    }
}

extension View {
    /// Draws a game's page in the colour of its picture (DesignKit `.pagePalette(_:)`), in light and
    /// dark mode: the page behind this view, the accent, and the text white or black by contrast.
    /// Sheets, the chat and the screens it opens go outside it: they keep the app's own page.
    func pageColour(of art: GameArt?) -> some View {
        modifier(GamePageColour(art: art))
    }
}

private struct GamePageColour: ViewModifier {
    let art: GameArt?
    @Environment(\.colorScheme) private var colorScheme
    @State private var loaded: PagePalette?

    private struct Request: Hashable {
        let art: GameArt?
        let colorScheme: ColorScheme
    }

    func body(content: Content) -> some View {
        // A picture the app holds colours the page from its first frame.
        let palette = art.flatMap { PagePalette.cached(key: $0.key, colorScheme: colorScheme) } ?? loaded
        content
            .background(.surfaceBackground)
            .pagePalette(palette)
            .animation(AppAnimation.gentleSpring, value: palette)
            .task(id: Request(art: art, colorScheme: colorScheme)) {
                guard let art else { return }
                loaded = await PagePalette.load(key: art.key, url: art.url, colorScheme: colorScheme)
            }
    }
}
