import UIKit
import DesignSupport
import PSNKit
import PlatinaCore
import PlatinaStore
import PlatinaAssistant

/// The App Store's screenshots (`-ScreenshotDemo`, scripts/capture_screenshots.sh): the app signed
/// in to a made-up library (`PSNDemo`) with a store in memory, its art drawn on the device
/// (`DemoArt`), Plati answering from a script (`AssistantDemoTransport`), and the person's own side
/// seeded after the first sync: the games they chase, past sessions with a journal, a session
/// running, ticks in the walkthrough, a question to Plati. Nothing reaches PSN, Plati's server or
/// iCloud, and the real store is not touched.
enum ScreenshotDemo {
    static let isOn = ProcessInfo.processInfo.arguments.contains("-ScreenshotDemo")

    /// A message's time: on the pictures the status bar's 9:41, else its own.
    static func chatTime(_ date: Date) -> Date {
        isOn ? Calendar.current.date(bySettingHour: 9, minute: 41, second: 0, of: date) ?? date : date
    }

    /// The game of the screenshots: Emberfall, and the chapter the player is in.
    static let gameId = AssistantDemoTransport.gameId
    static var chapterId: String { screen == .chapterFailed ? "c7" : AssistantDemoTransport.currentChapterId }

    /// The path's game on its pictures: Emberfall, with its walkthrough, or Neon Rally Zero, which has
    /// none. Outside the demo, the person's own.
    static var pathGameId: String? {
        guard isOn else { return nil }
        return screen == .pathPlain || screen == .aiguide ? plainGameId : gameId
    }
    private static let plainGameId = "NPWR90003_00"

    /// The game the library opens on its pictures.
    static var openedGameId: String {
        switch screen {
        case .gameLight: "NPWR90008_00"
        // Starwake: its platinum is earned, and few have rated it.
        case .ratingFew, .ratingOpen, .commentsEmpty: "NPWR90002_00"
        default: gameId
        }
    }

    /// The screen a screenshot opens on (`-ScreenshotScreen game`): the app goes there itself,
    /// the same on a phone and an iPad, so the UI test only waits and takes the picture.
    enum Screen: String {
        case path, library, game, guide, walkthrough, chapter, plati, session, profile
        /// Not in the store's frames: Platina Pro's screen, the subscriptions' picture for App
        /// Review (asc_metadata.py, the subscriptions part).
        case pro
        /// Not in the store's frames: a platinum's screen, its moment and the year's story, to look
        /// at on a simulator.
        case trophy, platinum, year
        /// Not in the store's frames: what the profile opens: the shelf, the statistics, the journal, a day of it.
        case shelf, statistics, journal, day
        /// Not in the store's frames: Settings, and Platina Plus of someone who has it.
        case settings, plus
        /// Not in the store's frames: the story of other years, by their platinums: one, two, three
        /// with long names, many; and a small year of a few bronzes (`yearSample`).
        case yearOne, yearTwo, yearLong, yearMany, yearSmall
        /// Not in the store's frames: the sheet with a platinum's picture for Stories and a post.
        case share
        /// Not in the store's frames: the path of a game with no walkthrough, and a walkthrough's
        /// step on the full screen.
        case pathPlain, steps
        /// Not in the store's frames: a chapter whose steps Plati's server did not bring.
        case chapterFailed
        /// Not in the store's frames: a game with a light cover (Skyforge Tactics), its page light too.
        case gameLight
        /// Not in the store's frames: Plati's empty chat with Plati as it is and in each outfit
        /// it puts on by itself (`PlatiOutfit`), in five things at once, then its wardrobe on an open outfit and a closed one.
        case bare, crown, hat, taqiya, dressed, wardrobe, closet
        /// Not in the store's frames: before the person allows sending data to Anthropic, the empty
        /// chat, Settings opened from it at the switch, and a walkthrough they asked to build.
        case consent, aisettings, aiguide
        /// Not in the store's frames: the players' ratings: on the platinum's moment once answered, on
        /// a game's page (many votes, few, the question open), the set of old platinums.
        case platinumRated, rating, ratingFew, ratingOpen, rateDeck
        /// Not in the store's frames: a game's comments, a game without any, the rules before the first
        /// one, the moderator's reports.
        case comments, commentsEmpty, commentRules, reports
        /// Not a screenshot: CI's hang probe (scripts/hang_probe.py) opens the game from the Path,
        /// as a tap on its card would.
        case pathGame

        var tab: AppTab {
            switch self {
            case .path, .session, .pathGame, .pathPlain, .steps, .aiguide: .path
            case .library, .game, .gameLight, .guide, .walkthrough, .chapter, .chapterFailed, .rating, .ratingFew, .ratingOpen, .comments, .commentsEmpty, .commentRules, .reports: .games
            case .plati, .bare, .crown, .hat, .taqiya, .dressed, .wardrobe, .closet, .consent, .aisettings: .plati
            case .profile, .settings, .plus, .shelf, .statistics, .journal, .day, .pro, .trophy, .platinum, .year, .yearOne, .yearTwo, .yearLong, .yearMany, .yearSmall, .share, .platinumRated, .rateDeck: .profile
            }
        }

        /// The library opens Emberfall: on a phone over the list, on an iPad beside it.
        var opensGame: Bool { [.library, .game, .gameLight, .guide, .walkthrough, .chapter, .chapterFailed, .rating, .ratingFew, .ratingOpen].contains(self) || opensComments }

        /// The game's comments over its page.
        var opensComments: Bool { [.comments, .commentsEmpty, .commentRules, .reports].contains(self) }

        /// The game's page scrolled to what stands under its header.
        var showsSections: Bool { [.guide, .rating, .ratingFew, .ratingOpen].contains(self) }

        /// A phone shows the open game, not the list.
        var showsGameOnPhone: Bool { self != .library }

        /// What Plati wears on this picture, whatever the day.
        var outfit: [PlatiOutfit]? {
            switch self {
            case .crown: [.crown]
            case .hat: [.partyHat]
            case .taqiya: [.taqiya]
            case .dressed: [.beanie, .starGlasses, .scarf, .cape, .piggyBank]
            default: nil
            }
        }

        /// The outfit in the middle of the wardrobe on its pictures.
        var triesOn: PlatiOutfit? {
            switch self {
            case .wardrobe: .headphones
            case .closet: .cape
            default: nil
            }
        }

        /// Plati's own pictures: its chat stays empty.
        var showsEmptyChat: Bool { [.bare, .crown, .hat, .taqiya, .dressed, .wardrobe, .closet].contains(self) || !allowsAI }

        /// The switch in Settings on this picture.
        var allowsAI: Bool { ![.consent, .aisettings, .aiguide].contains(self) }

        /// The person has Platina Plus on this picture.
        var isSubscriber: Bool { [.profile, .settings, .plus].contains(self) }

        var section: GameSection {
            switch self {
            case .guide: .guide
            case .walkthrough: .walkthrough
            default: .trophies
            }
        }

        /// The year's story, of the demo's library or a sample.
        var isYearStory: Bool { [.year, .yearOne, .yearTwo, .yearLong, .yearMany, .yearSmall].contains(self) }
    }

    static let screen: Screen? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard isOn, let index = arguments.firstIndex(of: "-ScreenshotScreen"), index + 1 < arguments.count else { return nil }
        return Screen(rawValue: arguments[index + 1])
    }()

    /// A client signed in to the demo library, in the app's language.
    static func client() -> PSNClient {
        PSNDemo.client(language: AppLanguage.psnLanguage)
    }

    /// The person's permission to send data to Anthropic: given, but on the pictures of its absence.
    static func setConsent() {
        UserDefaults.standard.set(screen?.allowsAI ?? true, forKey: AIConsent.key)
    }

    /// `RemotePhoto` draws the demo's `demo://` pictures.
    @MainActor
    static func installArt() {
        DesignKitPhotoLoader.loader = { key, url in
            let image = DemoArt.image(for: url)
            if let image { images[key] = image }
            return image
        }
        DesignKitPhotoLoader.cached = { key in images[key] }
    }

    @MainActor private static var images: [String: UIImage] = [:]

    // MARK: Other years

    /// The year the story tells on `yearOne` … `yearSmall`; `nil`: the demo library's own.
    static var yearSample: YearInReview? {
        let games: [(name: String, hours: Double)] = [
            ("Emberfall", 224), ("Hollowmere", 96), ("Neon Rally Zero", 41), ("Skyforge Tactics", 30), ("Ironclad Vanguard", 12),
        ]
        let long: [(name: String, hours: Double)] = [
            ("The Chronicles of Emberfall: Shadows of the Last Citadel", 1_224), ("Hollowmere: Definitive Collector's Edition", 640),
            ("Neon Rally Zero: Championship Trilogy Remastered", 88),
        ]
        switch screen {
        case .yearOne: return year(games, platinums: 1, trophies: 191)
        case .yearTwo: return year(games, platinums: 2, trophies: 191)
        case .yearLong: return year(long, platinums: 3, trophies: 2_480)
        case .yearMany: return year(games, platinums: 14, trophies: 731)
        case .yearSmall: return year([("Emberfall", 0.4)], platinums: 0, trophies: 3)
        default: return nil
        }
    }

    private static func year(_ games: [(name: String, hours: Double)], platinums: Int, trophies count: Int) -> YearInReview {
        let year = YearInReviewCalculator.defaultYear()
        let start = Calendar.current.date(from: DateComponents(year: year, month: 1, day: 1, hour: 12)) ?? Date()
        let trophies = (0..<count).map { index in
            let game = index % games.count
            let type: TrophyType = index < platinums ? .platinum : count < 10 || index % 3 > 0 ? .bronze : index % 4 == 0 ? .gold : .silver
            // Most of them in October, the rest over the year.
            let day = index < platinums ? 40 + index * 270 / max(platinums, 1) : index % 4 == 0 ? 273 + index % 9 : index * 7 % 340
            return EarnedTrophy(
                gameId: "sample-\(game)", gameName: games[game].name, trophyId: index,
                name: games[game].name.count > 30 ? "Keeper of the Last Light of the Citadel" : "Blademaster",
                type: type, earnedAt: start.addingTimeInterval(Double(day) * 86_400),
                earnedRate: type == .gold ? 1.4 : 38, iconURL: nil
            )
        }
        return YearInReviewCalculator.compute(
            year: year,
            games: games.enumerated().map {
                YearReviewGame(id: "sample-\($0.offset)", name: $0.element.name, playTime: $0.element.hours * 3_600,
                               firstPlayed: start, iconURL: URL(string: "demo://art/emberfall/icon"))
            },
            trophies: trophies
        )
    }

    // MARK: The person's side

    /// After the first sync: plans, sessions, the walkthrough's ticks, then the question to Plati.
    @MainActor
    static func prepare(_ app: AppModel) async {
        let store = app.store
        let now = Date()
        for (id, status) in plans {
            try? store.setPlan(status, for: id, at: now)
        }

        // Past sessions, oldest first, each around the trophy it earned.
        let english = AppLanguage.code == "en"
        for past in pastSessions {
            let start = now.addingTimeInterval(-past.daysAgo * 86_400 - past.hours * 1_800)
            guard let session = try? store.startSession(gameId: past.gameId, at: start) else { continue }
            try? store.recordEarned(past.earned, in: session)
            try? store.endSession(session, at: start.addingTimeInterval(past.hours * 3_600))
            if let summary = past.summary {
                try? store.setSummary(english ? summary.en : summary.ru, nextSteps: english ? summary.nextEn : summary.nextRu, for: session)
            }
        }
        // The session now: an hour and a half in, a trophy earned, two goals.
        if let running = try? store.startSession(gameId: gameId, at: now.addingTimeInterval(-84 * 60)) {
            try? store.setGoals([8, 7], for: running)
            try? store.recordEarned([19], in: running)
        }
        app.sessions.adoptRunningSession()

        // The walkthrough: the plan, the current chapter, two steps ticked.
        let walkthroughs = app.assistant.walkthroughs
        await walkthroughs.fetchCached(gameId: gameId)
        await walkthroughs.fetchCachedChapter(gameId: gameId, chapterId: AssistantDemoTransport.currentChapterId)
        for step in AssistantDemoTransport.checkedStepIds {
            walkthroughs.setStep(step, done: true, gameId: gameId, chapterId: AssistantDemoTransport.currentChapterId)
        }
        await app.assistant.guides.fetchCached(gameId: gameId)
        if screen == .steps { app.stepsGameId = gameId }
        if screen == .chapterFailed { await walkthroughs.buildChapter(gameId: gameId, chapterId: chapterId) }

        if screen == .aiguide { await walkthroughs.build(gameId: plainGameId) }

        if screen?.showsEmptyChat == true { return }

        // Plati's answer, with its cards, in the Plati tab.
        await app.assistant.thread(gameId: nil).send(AssistantDemoTransport.question(language: AppLanguage.code))

        if screen == .platinum || screen == .platinumRated, let game = (try? store.games())?.first(where: \.isPlatinumEarned) {
            if screen == .platinumRated { app.ratings.rate(.hard, hours: app.ratings.playedHours(game), gameId: game.id) }
            app.celebratePlatinum(gameId: game.id)
        }
        if screen == .share {
            app.sharedGame = (try? store.games())?.first(where: \.isPlatinumEarned)
        }
    }

    private static let plans: [(String, GamePlanStatus)] = [
        (gameId, .chasing),
        (plainGameId, .chasing), // Neon Rally Zero
        ("NPWR90005_00", .chasing), // Hollowmere
        ("NPWR90007_00", .later), // Ironclad Vanguard
    ]

    private struct PastSession {
        let gameId: String
        let daysAgo: Double
        let hours: Double
        let earned: [Int]
        var summary: (en: String, ru: String, nextEn: String, nextRu: String)?
    }

    private static let pastSessions: [PastSession] = [
        PastSession(gameId: gameId, daysAgo: 11, hours: 2.2, earned: [13]),
        PastSession(gameId: "NPWR90005_00", daysAgo: 9.4, hours: 1.4, earned: []),
        PastSession(gameId: gameId, daysAgo: 9, hours: 1.8, earned: [12]),
        PastSession(gameId: gameId, daysAgo: 7, hours: 2.5, earned: [16]),
        PastSession(gameId: gameId, daysAgo: 5, hours: 1.6, earned: [17]),
        PastSession(gameId: gameId, daysAgo: 4, hours: 2.0, earned: [20]),
        PastSession(gameId: gameId, daysAgo: 3, hours: 1.7, earned: [21]),
        PastSession(gameId: "NPWR90003_00", daysAgo: 2.6, hours: 1.2, earned: []),
        PastSession(
            gameId: gameId, daysAgo: 2, hours: 2.3, earned: [18],
            summary: (
                "Crossed the Blackwood at night and earned Night Rider. Mira's quest and the golden carp are done: nothing missable is left behind.",
                "Пересекли Чёрный лес ночью и получили «Ночного всадника». Задание Миры и золотой карп готовы: ничего пропускаемого позади не осталось.",
                "Chapter 6: the Citadel Gate. Save before the oath.",
                "Глава 6: врата Цитадели. Сохранитесь перед клятвой."
            )
        ),
    ]
}
