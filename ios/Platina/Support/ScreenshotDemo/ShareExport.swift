import SwiftUI
import UIKit
import DesignComponents
import PSNKit
import PlatinaCore
import PlatinaStore

/// TEMP, never merged: the shared pictures as files, to look at.
@MainActor
enum ShareExport {
    static func run(_ store: LibraryStore) async {
        let folder = URL(fileURLWithPath: "/tmp/platina-share/\(AppLanguage.code)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var log = ""
        let games = (try? store.games()) ?? []
        for game in games {
            let start = Date()
            let model = await GameShareModel(game: game)
            log += "\(game.name) load \(Int(Date().timeIntervalSince(start) * 1000)) ms\n"
            for format in ShareCard.Format.allCases {
                log += save(GameShareCard(model: model, format: format), format, folder, game.id)
            }
        }
        // The same cards with a square cover alone, and with no picture.
        if let game = games.first(where: \.isPlatinumEarned), let long = games.first {
            let icon = game.iconURL.flatMap { DemoArt.image(for: $0) }
            let square = await ShareCard.Cover.make(art: nil, picture: icon)
            let none = await SharePicture.cover(of: nil)
            for format in ShareCard.Format.allCases {
                var model = await GameShareModel(game: game)
                model.cover = square
                log += save(GameShareCard(model: model, format: format), format, folder, "square")
                var bare = await GameShareModel(game: long)
                bare.cover = none
                bare.name = "The Lord of the Rings: The Return of the King, Extended Edition"
                bare.earned = TrophyCounts(bronze: 127, silver: 34, gold: 12, platinum: 1)
                bare.defined = bare.earned
                log += save(GameShareCard(model: bare, format: format), format, folder, "none")
            }
        }
        if let trophies = try? store.earnedTrophies() {
            for year in YearInReviewCalculator.years(trophies: trophies).prefix(2) {
                let review = YearInReviewCalculator.compute(year: year, games: games.map(\.yearReview), trophies: trophies)
                let model = await YearShareModel(review: review, onlineId: "Platina_Hunter", games: games)
                for format in ShareCard.Format.allCases {
                    log += save(YearShareCard(model: model, format: format), format, folder, "year-\(year)")
                }
            }
        }
        try? log.write(to: folder.appendingPathComponent("log.txt"), atomically: true, encoding: .utf8)
    }

    private static func save(_ card: some View, _ format: ShareCard.Format, _ folder: URL, _ name: String) -> String {
        let start = Date()
        let renderer = ImageRenderer(content: card.frame(width: format.width, height: format.height).environment(\.colorScheme, .dark))
        renderer.scale = ShareCard.Format.scale
        guard let image = renderer.uiImage, let data = image.pngData() else { return "\(name) \(format.rawValue) FAILED\n" }
        let time = Int(Date().timeIntervalSince(start) * 1000)
        try? data.write(to: folder.appendingPathComponent("\(name)-\(format.rawValue).png"))
        return "\(name) \(format.rawValue) \(image.cgImage?.width ?? 0)x\(image.cgImage?.height ?? 0) draw \(time) ms\n"
    }
}
