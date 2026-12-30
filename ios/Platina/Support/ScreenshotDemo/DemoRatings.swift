import PlatinaAssistant

/// The players' ratings on the screenshots' made-up library: many for Emberfall, a few for the rest.
/// Nothing reaches the server.
struct DemoRatings: RatingsTransport {
    func ratings(of games: [String]) async throws -> [RatingAnswer] {
        games.map { answer($0, votes: $0 == ScreenshotDemo.gameId ? 129 : 4) }
    }

    func vote(_ votes: [RatingVote], voter: String) async throws -> [RatingAnswer] {
        votes.map { answer($0.game, votes: 129) }
    }

    func ownVotes(voter: String) async throws -> [RatingOwnVote] { [] }

    func remove(game: String?, voter: String) async throws {}

    private func answer(_ game: String, votes: Int) -> RatingAnswer {
        guard votes >= 5 else { return RatingAnswer(game: game, count: votes) }
        return RatingAnswer(
            game: game, count: votes, average: 3.6, levels: [6, 13, 32, 54, 24],
            hours: .init(median: 41, low: 34, high: 52)
        )
    }
}
