#if canImport(SwiftData)
import Foundation
import Observation
import os
import PSNKit
import PlatinaCore
import PlatinaAssistant

/// The players' ratings of platinums (docs/assistant.md §11): the person's votes go to the server
/// from here, at once or after the next sync, and what the others say comes back into the store,
/// where the screens read it.
@MainActor
@Observable
public final class RatingsService {
    /// How long a game's numbers stay fresh.
    public static let freshFor: TimeInterval = 24 * 3600

    private let store: LibraryStore
    private let transport: (any RatingsTransport)?
    @ObservationIgnored private var sending: Task<Void, Never>?
    @ObservationIgnored private var loading: Set<String> = []

    private static let log = Logger(subsystem: "dakacom.Platina", category: "Ratings")

    /// `transport` nil: no server, or a device that cannot sign (a Mac). Nothing to rate with then.
    public init(store: LibraryStore, transport: (any RatingsTransport)?) {
        self.store = store
        self.transport = transport
    }

    public var isAvailable: Bool { transport != nil }

    private var voter: String? {
        (try? store.profile()).flatMap { $0 }.map { RatingVoter.code(accountId: $0.accountId) }
    }

    // MARK: The person's votes

    /// The hours to the game's platinum by PlayStation's count, where it can be told.
    public func playedHours(_ game: GameRecord) -> Double? {
        PlatinumHours.hours(playTime: game.playSeconds, lastPlayed: game.lastPlayed, platinumAt: game.platinumTrophy?.earnedAt)
    }

    public func rate(_ difficulty: PlatinumDifficulty, hours: Double?, gameId: String) {
        try? store.setRating(difficulty, hours: hours, for: gameId)
        try? store.mirrorRating(of: gameId, to: twins(of: gameId))
        send()
    }

    public func takeBack(gameId: String) {
        let twins = twins(of: gameId)
        try? store.setRating(nil, hours: nil, for: gameId)
        try? store.mirrorRating(of: gameId, to: twins)
        send()
    }

    /// The same game's other lists in the library (PS4 and PS5): the server keeps one vote for them.
    private func twins(of gameId: String) -> [String] {
        guard let games = try? store.games(), let game = games.first(where: { $0.id == gameId }), let shape = game.trophyShape else { return [] }
        return games.filter { $0.id != gameId && $0.name == game.name && $0.trophyShape == shape }.map(\.id)
    }

    public func skip(gameId: String) {
        try? store.skipRating(for: gameId)
    }

    /// The next old platinums to rate, the rarest first; empty where all are answered.
    public func deck() -> [PlatinumRatingDeck.Candidate] {
        guard isAvailable, let earned = try? store.earnedTrophies(), let ratings = try? store.ratings() else { return [] }
        let answered = ratings.filter { $0.isSkipped || $0.difficultyRaw != nil }.map(\.gameId)
        let candidates = earned
            .filter { $0.type == .platinum }
            .map { PlatinumRatingDeck.Candidate(id: $0.gameId, name: $0.gameName, rate: $0.earnedRate, earnedAt: $0.earnedAt) }
        // Two lists of one game are asked about once.
        let repeated = Dictionary(grouping: candidates, by: \.name).filter { $0.value.count > 1 }
        var left = Set(answered)
        for (_, lists) in repeated {
            var kept = lists.filter { left.contains($0.id) }.map(\.id)
            for list in lists where !left.contains(list.id) {
                let isTwin = !Set(twins(of: list.id)).isDisjoint(with: kept)
                if isTwin { left.insert(list.id) } else { kept.append(list.id) }
            }
        }
        return PlatinumRatingDeck.next(candidates, answered: left)
    }

    /// Takes every vote of the person's off the server. Throws: nothing was removed.
    public func removeAll() async throws {
        guard let transport, let voter else { return }
        // A vote on its way would come after the removal.
        await sending?.value
        try await transport.remove(game: nil, voter: voter)
        try store.forgetOwnRatings()
    }

    // MARK: The server

    /// After a sync: the votes left from without a network. Nothing goes out for someone who has
    /// not rated anything.
    public func refresh() async {
        fillHours()
        send()
        await sending?.value
    }

    /// Before signing out, which forgets what is not sent: a few seconds for it to go.
    public func flush(within limit: Duration = .seconds(4)) async {
        send()
        guard let sending else { return }
        let timer = Task {
            try? await Task.sleep(for: limit)
            if !Task.isCancelled { sending.cancel() }
        }
        await sending.value
        timer.cancel()
    }

    /// On the platinum's moment PSN has not counted its session yet: the hours join the vote once it has.
    private func fillHours() {
        guard let ratings = try? store.ratings() else { return }
        for record in ratings where record.changedAt != nil && record.hours == nil {
            guard let difficulty = record.difficulty, let game = try? store.game(record.gameId), let hours = playedHours(game) else { continue }
            try? store.setRating(difficulty, hours: hours, for: record.gameId)
        }
    }

    /// Before the set of old platinums: the votes given on another phone, once per account.
    public func restore() async {
        guard let transport, let voter, (try? store.profile())??.ratingsRestoredAt == nil else { return }
        do {
            let votes = try await transport.ownVotes(voter: voter)
            guard self.voter == voter else { return }
            try store.restoreRatings(votes.compactMap { vote in
                PlatinumDifficulty(rawValue: vote.difficulty).map { (vote.game, $0, vote.hours) }
            })
            try store.profile()?.ratingsRestoredAt = .now
            try store.commit()
        } catch {
            Self.log.error("Own ratings failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Sends what is not sent, one request at a time; a vote changed meanwhile goes next.
    private func send() {
        guard sending == nil, let transport else { return }
        sending = Task {
            defer { sending = nil }
            while let voter, await sendOnce(transport, voter) {}
        }
    }

    /// True: something was sent, and there may be more.
    private func sendOnce(_ transport: any RatingsTransport, _ voter: String) async -> Bool {
        guard let unsent = try? store.ratings().filter({ !$0.isSent }), !unsent.isEmpty else { return false }
        do {
            if let removed = unsent.first(where: { $0.difficultyRaw == nil }) {
                let sent = [(gameId: removed.gameId, changedAt: removed.changedAt)]
                try await transport.remove(game: removed.gameId, voter: voter)
                try store.ratingsSent(sent)
                try save(try await transport.ratings(of: sent.map(\.gameId)))
                return true
            }
            // A game that has left the library keeps its vote here, unsent.
            let batch = unsent.compactMap { record in vote(record).map { (vote: $0, changedAt: record.changedAt) } }.prefix(ratingsPerRequest)
            guard !batch.isEmpty else { return false }
            let sent = batch.map { (gameId: $0.vote.game, changedAt: $0.changedAt) }
            let votes = batch.map(\.vote)
            let answers = try await transport.vote(votes, voter: voter)
            try store.ratingsSent(sent)
            try save(answers)
            return true
        } catch {
            // Kept: the next sync tries again.
            Self.log.error("Rating not sent: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    private func vote(_ record: PlatinumRatingRecord) -> RatingVote? {
        guard let difficulty = record.difficultyRaw, let game = try? store.game(record.gameId) else { return nil }
        return RatingVote(game: record.gameId, name: game.name, shape: game.trophyShape, difficulty: difficulty, hours: record.hours)
    }

    /// The numbers of these games, those not fresh; quiet when the server does not answer.
    public func load(_ gameIds: [String], now: Date = .now) async {
        guard let transport else { return }
        let known = Dictionary((try? store.ratings())?.map { ($0.gameId, $0.checkedAt) } ?? [], uniquingKeysWith: { first, _ in first })
        let due = gameIds.filter { id in
            guard !loading.contains(id) else { return false }
            guard let checked = known[id] ?? nil else { return true }
            return now.timeIntervalSince(checked) > Self.freshFor
        }.prefix(ratingsPerRequest)
        guard !due.isEmpty else { return }
        loading.formUnion(due)
        defer { loading.subtract(due) }
        do {
            let answers = try await transport.ratings(of: Array(due))
            // A vote given meanwhile brings numbers of its own, newer than these.
            try save(answers.filter { answer in ((try? store.rating(answer.game))??.changedAt ?? .distantPast) <= now }, at: now)
        } catch {
            Self.log.error("Ratings failed: \(String(describing: error), privacy: .public)")
        }
    }

    private func save(_ answers: [RatingAnswer], at date: Date = .now) throws {
        try store.saveRatings(
            Dictionary(answers.map { ($0.game, Self.summary($0)) }, uniquingKeysWith: { first, _ in first }), at: date
        )
    }

    static func summary(_ answer: RatingAnswer) -> PlatinumRatingSummary {
        PlatinumRatingSummary(
            count: answer.count,
            average: answer.average,
            levels: answer.levels ?? [],
            hours: answer.hours.map { .init(median: $0.median, low: $0.low, high: $0.high) }
        )
    }
}

extension GameRecord {
    /// The game's platinum, once its trophies are here.
    public var platinumTrophy: TrophyRecord? { trophies.first { $0.type == .platinum } }

    /// "30-12-4": the base game's bronze, silver and gold trophies; nil until they are here.
    var trophyShape: String? {
        let base = trophies.filter { $0.groupId == "default" }
        guard !base.isEmpty else { return nil }
        return [TrophyType.bronze, .silver, .gold].map { type in String(base.count(where: { $0.type == type })) }.joined(separator: "-")
    }
}
#endif
