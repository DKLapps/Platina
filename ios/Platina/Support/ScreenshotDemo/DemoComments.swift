import Foundation
import PlatinaAssistant

/// The players' comments on the screenshots' made-up library: a thread under Emberfall, nothing under the
/// rest. Nothing reaches the server.
struct DemoComments: CommentsTransport {
    /// Of its own and empty at every launch: the person's blocks and agreement stay out of it.
    @MainActor static let defaults: UserDefaults = {
        let name = "comments.demo"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defaults.removePersistentDomain(forName: name)
        // On the moderator's picture the person writes already.
        defaults.set(ScreenshotDemo.screen == .comments || ScreenshotDemo.screen == .reports, forKey: "comments.rulesAccepted")
        return defaults
    }()

    private var isEnglish: Bool { AppLanguage.code == "en" }

    private func comment(
        _ id: Int, hours: Double, _ name: String, platinum: Bool = false, en: String, ru: String,
        answered: String? = nil, replies: [GameComment] = []
    ) -> GameComment {
        GameComment(
            id: id, date: .now.addingTimeInterval(-hours * 3_600), author: "demo-\(name)", name: name, hasPlatinum: platinum,
            text: isEnglish ? en : ru, answered: answered, replies: replies
        )
    }

    func comments(of game: CommentDraft.Game, before: Int?) async throws -> CommentsPage {
        guard game.game == ScreenshotDemo.gameId else { return CommentsPage(count: 0, comments: []) }
        return CommentsPage(count: 6, comments: [
            comment(6, hours: 3, "mira_lumen", platinum: true,
                    en: "Finish Mira's quest before chapter 6. The gate closes behind you and the golden carp is gone for good.",
                    ru: "Закончите задание Миры до 6 главы. Врата закроются, и золотого карпа уже не поймать.",
                    replies: [
                        comment(7, hours: 2, "kostya_trophies", en: "Thank you, I was about to go in", ru: "Спасибо, как раз собирался туда"),
                        comment(8, hours: 1, "night_owl_07", platinum: true, en: "A save before the oath helps too", ru: "Сохранение перед клятвой тоже выручит", answered: "kostya_trophies"),
                    ]),
            comment(5, hours: 28, "ironpaw", platinum: true,
                    en: "41 hours. Untouchable is easier with the bow on the second boss.",
                    ru: "41 час. «Неприкасаемого» проще взять с луком на втором боссе."),
            comment(3, hours: 75, "Selene-K", en: "Does the hunt count in co-op?", ru: "А охота засчитывается в кооперативе?"),
        ])
    }

    func write(_ draft: CommentDraft) async throws -> GameComment {
        GameComment(id: Int.random(in: 100...100_000), date: .now, author: CommentAuthor.code(voter: draft.voter), name: draft.name, hasPlatinum: draft.platinum, text: draft.text)
    }

    func erase(id: Int?, voter: String) async throws {}
    func report(id: Int, reason: CommentReport, voter: String) async throws {}

    func unblock(author: String, voter: String) async throws {}

    func standing(voter: String, name: String) async throws -> CommentStanding {
        CommentStanding(moderator: ScreenshotDemo.screen == .reports, waiting: 2)
    }

    func reported(voter: String, name: String) async throws -> [ReportedComment] {
        [
            ReportedComment(id: 41, at: Date.now.timeIntervalSince1970 * 1000 - 5_400_000, game: ScreenshotDemo.gameId, gameName: "Emberfall", name: "grumble99",
                            text: isEnglish ? "Whoever needs a guide here should not play at all" : "Кому тут нужен гайд, тому вообще играть не стоит",
                            hidden: true, reasons: ["abuse": 2, "block": 1]),
            ReportedComment(id: 44, at: Date.now.timeIntervalSince1970 * 1000 - 600_000, game: "NPWR90005_00", gameName: "Hollowmere", name: "ironpaw",
                            text: isEnglish ? "The lighthouse keeper is the last boss" : "Смотритель маяка и есть последний босс",
                            hidden: false, reasons: ["spoiler": 1]),
        ]
    }

    func decide(id: Int, _ decision: CommentDecision, voter: String, name: String) async throws {}
}
