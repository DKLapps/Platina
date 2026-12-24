#if canImport(SwiftData)
import Foundation
import SwiftData
import Testing
import PSNKit
import PlatinaCore
import PlatinaAssistant
@testable import PlatinaStore

/// PSN as the fixtures describe it: two PS5 games and a Vita one (not followed), one game played.
final class FakePSN: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var paths: [String] = []
    var refreshFails = false
    /// The dice trophy (12) is earned from now on.
    var diceEarned = false
    /// Bloodborne is a PS4 game (the fixtures' Vita list becomes PS4's) and was played on the
    /// console under its PS4 title, CUSA00207_00.
    var playsPS4 = false

    var requestedPaths: [String] { lock.withLock { paths } }

    func resetLog() {
        lock.withLock { paths.removeAll() }
    }

    func send(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse) {
        let url = request.url!
        let path = url.path
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let offset = query.first { $0.name == "offset" }?.value
        let (failsRefresh, isExpired, dice, ps4) = lock.withLock { () -> (Bool, Bool, Bool, Bool) in
            paths.append(path)
            return (refreshFails, refreshFails && request.value(forHTTPHeaderField: "Authorization")?.hasPrefix("Bearer") == true, diceEarned, playsPS4)
        }

        let status: Int
        let body: Data
        switch true {
        case path.hasSuffix("/graphql/v1/op"):
            // PlayStation's Game Help for the first game: the dice trophy (12) has a hint.
            let operation = query.first { $0.name == "operationName" }?.value
            status = 200
            body = Data((operation == "metGetHintAvailability" ? Self.hints : Self.tips).utf8)
        case path.hasSuffix("/oauth/token"):
            if failsRefresh {
                (status, body) = (400, Data(#"{"error":"invalid_grant"}"#.utf8))
            } else {
                (status, body) = (200, Data(#"{"access_token":"a2","expires_in":3600,"refresh_token":"r2","refresh_token_expires_in":5183999}"#.utf8))
            }
        case isExpired:
            (status, body) = (401, Data())
        case path.hasSuffix("/trophySummary"):
            (status, body) = (200, try fixture("trophySummary"))
        case path.hasSuffix("/users/me/friends"):
            (status, body) = (200, Data(#"{"friends":["111","222"],"totalItemCount":2}"#.utf8))
        case path.hasSuffix("/users/111/trophyTitles"):
            (status, body) = (200, try fixture(offset == "0" ? "trophyTitles-page1" : "trophyTitles-page2"))
        case path.hasSuffix("/users/222/trophyTitles"):
            // This friend hides their trophies.
            (status, body) = (403, Data(#"{"error":{"code":2240526,"message":"Not permitted by access control"}}"#.utf8))
        case path.hasSuffix("/profiles"):
            (status, body) = (200, try fixture("profile"))
        case path.hasSuffix("/users/me/trophyTitles"):
            let page = try fixture(offset == "0" ? "trophyTitles-page1" : "trophyTitles-page2")
            (status, body) = (200, try ps4 ? Self.bloodborneOnPS4(page) : page)
        case path.contains("/users/me/npCommunicationIds/") && path.hasSuffix("/trophyGroups"):
            (status, body) = (200, try fixture(dice ? "titleProgress" : "titleProgress-before"))
        case path.hasSuffix("/trophyGroups"):
            (status, body) = (200, try fixture("trophyGroups"))
        case path.contains("/users/me/npCommunicationIds/"):
            (status, body) = (200, try fixture(dice ? "earnedTrophies-after" : "earnedTrophies"))
        case path.contains("/npCommunicationIds/"):
            (status, body) = (200, try fixture("titleTrophies"))
        case path.hasSuffix("/titles/trophyTitles"):
            // Only the titles asked about are answered, as PSN does.
            let asked = query.first { $0.name == "npTitleIds" }?.value?.split(separator: ",") ?? []
            let links = try fixture("trophyLinks")
            (status, body) = (200, try ps4 && asked.contains("CUSA00207_00") ? Self.addingBloodborneLink(links) : links)
        case path.contains("/gamelist/"):
            let played = try fixture("playedGames")
            (status, body) = (200, try ps4 ? Self.addingBloodbornePlayed(played) : played)
        default:
            (status, body) = (404, Data())
        }
        return (body, HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: [:])!)
    }

    // MARK: PS4

    private static func json(_ data: Data) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    /// The fixtures' Bloodborne list as a PS4 game's.
    static func bloodborneOnPS4(_ page: Data) throws -> Data {
        var object = try json(page)
        let titles = try #require(object["trophyTitles"] as? [[String: Any]])
        object["trophyTitles"] = titles.map { title in
            var title = title
            if title["npCommunicationId"] as? String == "NPWR10600_00" { title["trophyTitlePlatform"] = "PS4" }
            return title
        }
        return try JSONSerialization.data(withJSONObject: object)
    }

    /// Bloodborne's PS4 title in the game list: ten hours, its cover and the store's background.
    static func addingBloodbornePlayed(_ page: Data) throws -> Data {
        var object = try json(page)
        var titles = try #require(object["titles"] as? [[String: Any]])
        titles.append([
            "titleId": "CUSA00207_00",
            "name": "Bloodborne",
            "imageUrl": "https://image.api.playstation.com/bloodborne.png",
            "category": "ps4_game",
            "playCount": 12,
            "concept": ["media": ["images": [
                ["url": "https://image.api.playstation.com/bloodborne-bg.jpg", "type": "BACKGROUND"],
            ]]],
            "firstPlayedDateTime": "2020-03-01T10:00:00.00Z",
            "lastPlayedDateTime": "2026-11-28T21:00:00.00Z",
            "playDuration": "PT10H",
        ])
        object["titles"] = titles
        object["totalItemCount"] = titles.count
        object["nextOffset"] = titles.count
        return try JSONSerialization.data(withJSONObject: object)
    }

    /// PSN's answer for CUSA00207_00: Bloodborne's PS4 list.
    static func addingBloodborneLink(_ links: Data) throws -> Data {
        var object = try json(links)
        var titles = try #require(object["titles"] as? [[String: Any]])
        titles.append([
            "npTitleId": "CUSA00207_00",
            "trophyTitles": [["npServiceName": "trophy", "npCommunicationId": "NPWR10600_00"]],
        ])
        object["titles"] = titles
        return try JSONSerialization.data(withJSONObject: object)
    }

    static let hints = #"{"data":{"hintAvailabilityRetrieve":{"trophies":[{"trophyId":"12","udsObjectId":"DICE","helpType":"HINT"}]}}}"#
    static let tips = #"{"data":{"tipsRetrieve":{"hasAccess":true,"trophies":[{"trophyId":"12","groups":[{"tipContents":[{"tipId":"T1","displayName":"Knucklebones","description":"Win a game of knucklebones against Ratau. ","mediaType":"VIDEO","mediaUrl":"https://gms-ght.playstation-cloud.com/v.m3u8"}]}]}]}}}"#

    private func fixture(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }
}

private let validTokens = PSNTokens(
    accessToken: "a1",
    accessTokenExpiresAt: Date().addingTimeInterval(3600),
    refreshToken: "r1",
    refreshTokenExpiresAt: Date().addingTimeInterval(86_400)
)

/// A clock the tests move by hand.
final class TestClock: @unchecked Sendable {
    var now = Date(timeIntervalSince1970: 2_000_000_000)
    func advance(_ seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
}

@MainActor
private func makeSync(budget: Int = 60) throws -> (LibrarySync, LibraryStore, FakePSN) {
    let store = LibraryStore(container: try LibraryStore.makeContainer(inMemory: true))
    let psn = FakePSN()
    let client = PSNClient(store: InMemoryTokenStore(validTokens), transport: psn, language: "ru-RU")
    let sync = LibrarySync(client: client, store: store, requestBudget: budget, minimumInterval: 600)
    return (sync, store, psn)
}

/// What a fake server was asked, in order.
private actor Asked {
    private(set) var all: [String] = []
    func add(_ value: String) { all.append(value) }
}

private func isTrophyRequest(_ path: String) -> Bool {
    path.contains("/npCommunicationIds/")
}

@MainActor
@Suite("Store and sync")
struct StoreTests {
    @Test("A first sync fills games, trophies, groups, time and the profile")
    func firstSync() async throws {
        let (sync, store, _) = try makeSync()
        await sync.sync()

        #expect(sync.status == .idle)
        #expect(sync.lastSyncedAt != nil)
        #expect(sync.pendingGames == 0)

        let games = try store.games()
        #expect(Set(games.map(\.id)) == ["NPWR28536_00", "NPWR20188_00"])

        let lamb = try #require(try store.game("NPWR28536_00"))
        #expect(lamb.trophies.count == 3)
        #expect(lamb.groups.count == 2)
        #expect(lamb.hasCurrentDetails)
        #expect(lamb.playSeconds == 137_525)
        #expect(lamb.playCount == 41)
        #expect(lamb.coverURLString?.hasSuffix("cotl-ru.png") == true)
        #expect(lamb.trophies.first { $0.trophyId == 12 }?.progress?.current == 3)

        let profile = try #require(try store.profile())
        #expect(profile.level == 412)
        #expect(profile.onlineId == "trophy_hunter")

        #expect(try store.earnedTrophies().count == 2)
        // Neither earned one is ultra rare (Fixtures/earnedTrophies.json).
        #expect(try !store.hasUltraRareTrophy())
    }

    @Test("A PS4 game gets its time, cover and art from the game list")
    func ps4PlayTime() async throws {
        let (sync, store, psn) = try makeSync()
        psn.playsPS4 = true
        await sync.sync()

        let bloodborne = try #require(try store.game("NPWR10600_00"))
        #expect(bloodborne.isPS4)
        #expect(bloodborne.playSeconds == 36_000)
        #expect(bloodborne.playCount == 12)
        #expect(bloodborne.coverURLString?.hasSuffix("bloodborne.png") == true)
        #expect(bloodborne.artURLString?.hasSuffix("bloodborne-bg.jpg") == true)
        // The PS5 game keeps its time.
        #expect(try store.game("NPWR28536_00")?.playSeconds == 137_525)
    }

    @Test("A sync that finds nothing new saves only the time it ran")
    func quietSyncSavesOnce() async throws {
        let (sync, store, _) = try makeSync()
        await sync.sync()

        // Every save makes every screen on the store read again: rewriting what did not change
        // redrew the whole library after each sync.
        final class Counter: @unchecked Sendable { var saves = 0 }
        let counter = Counter()
        let observer = NotificationCenter.default.addObserver(
            forName: ModelContext.didSave, object: store.context, queue: nil
        ) { _ in counter.saves += 1 }
        defer { NotificationCenter.default.removeObserver(observer) }

        await sync.sync(force: true)
        #expect(sync.status == .idle)
        #expect(counter.saves == 1)
        #expect(store.context.hasChanges == false)
    }

    @Test("A sync with nothing changed fetches no trophies and asks no title twice")
    func quietSync() async throws {
        let (sync, _, psn) = try makeSync()
        await sync.sync()
        psn.resetLog()

        await sync.sync(force: true)
        #expect(sync.status == .idle)
        #expect(!psn.requestedPaths.contains(where: isTrophyRequest))
        #expect(!psn.requestedPaths.contains { $0.hasSuffix("/titles/trophyTitles") })
    }

    @Test("Without force, a recent sync is not repeated")
    func throttled() async throws {
        let (sync, _, psn) = try makeSync()
        await sync.sync()
        psn.resetLog()
        await sync.sync()
        #expect(psn.requestedPaths.isEmpty)
    }

    @Test("After a sign-out's reset and the cache erased, the next sync runs at once")
    func resetAfterSignOut() async throws {
        let (sync, store, psn) = try makeSync()
        await sync.sync()
        try store.eraseCache()
        sync.reset()
        #expect(sync.lastSyncedAt == nil)
        psn.resetLog()

        await sync.sync()
        #expect(psn.requestedPaths.contains { $0.hasSuffix("/trophySummary") })
        #expect(try !store.games().isEmpty)
    }

    @Test("A small budget leaves games for the next sync, which takes them even without force")
    func budget() async throws {
        let (sync, store, psn) = try makeSync(budget: 2)
        await sync.sync()
        #expect(sync.pendingGames == 1)
        let fetched = try store.games().filter(\.hasCurrentDetails).map(\.id)
        #expect(fetched == ["NPWR28536_00"])

        psn.resetLog()
        await sync.sync()
        #expect(sync.pendingGames == 0)
        #expect(try store.games().allSatisfy(\.hasCurrentDetails))
    }

    @Test("A dead session fails the sync and reports it")
    func sessionExpired() async throws {
        let (sync, _, psn) = try makeSync()
        psn.refreshFails = true
        var reported: PSNError?
        sync.onError = { reported = $0 }
        await sync.sync()
        #expect(sync.status == .failed(.sessionExpired))
        #expect(reported == .sessionExpired)
    }

    @Test("A game PSN no longer lists leaves the store with its trophies")
    func hiddenGame() async throws {
        let (sync, store, _) = try makeSync()
        await sync.sync()
        let remaining = try #require(try store.game("NPWR20188_00")).title
        try store.save(titles: [remaining])
        #expect(try store.games().map(\.id) == ["NPWR20188_00"])
        let orphans = try store.context.fetch(FetchDescriptor<TrophyRecord>(predicate: #Predicate { $0.gameId == "NPWR28536_00" }))
        #expect(orphans.isEmpty)
    }

    @Test("Estimates: only platinums to chase are asked, and not again soon")
    func estimates() async throws {
        let (sync, store, _) = try makeSync()
        await sync.sync()
        for game in try store.games() {
            game.definedPlatinum = 1
            game.earnedPlatinum = 0
        }
        let elden = try #require(try store.game("NPWR20188_00"))
        elden.earnedPlatinum = 1
        try store.context.save()

        let page = Data(#"""
        {"npCommunicationId":"NPWR28536_00","npServiceName":"trophy2","platform":"PS5","title":"Cult of the Lamb",
         "url":"https://stratege.ru/ps5/games/cult_of_the_lamb/trophies/spisok","owners":10,"platinumPercent":31.2,
         "averagePlatinumHours":14,"summary":{"difficulty":4,"hoursMin":10,"hoursMax":15},"rarity":[]}
        """#.utf8)
        let lamb = try JSONDecoder().decode(CatalogLookup.self, from: page)
        let asked = Asked()
        let service = PlatinumEstimateService(store: store) { _, platform, listId in
            await asked.add("\(listId) \(platform)")
            return listId == "NPWR28536_00" ? lamb : nil
        }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        await service.refresh(now: now)
        // The earned platinum is not asked.
        #expect(await asked.all == ["NPWR28536_00 PS5"])
        #expect(try store.estimates()["NPWR28536_00"] == PlatinumEstimate(difficulty: 4, hoursMin: 10, hoursMax: 15, averageHours: 14))

        await service.refresh(now: now.addingTimeInterval(24 * 3600))
        #expect(await asked.all.count == 1)

        try store.eraseCache()
        #expect(try store.estimateRecords().isEmpty)
    }

    @Test("Plans live in the person's own store and survive erasing the cache")
    func plans() async throws {
        let (sync, store, _) = try makeSync()
        await sync.sync()
        try store.setPlan(.chasing, for: "NPWR28536_00")
        try store.setPlan(.later, for: "NPWR28536_00")
        #expect(try store.plans() == ["NPWR28536_00": .later])

        try store.eraseCache()
        #expect(try store.games().isEmpty)
        #expect(try store.profile() == nil)
        #expect(try store.plans() == ["NPWR28536_00": .later])
    }

    @Test("Opening a game fetches its trophies when they are behind")
    func refreshGame() async throws {
        let (sync, store, psn) = try makeSync(budget: 2)
        await sync.sync()
        let astro = try #require(try store.game("NPWR20188_00"))
        #expect(!astro.hasCurrentDetails)

        psn.resetLog()
        await sync.refreshGame("NPWR20188_00")
        #expect(astro.hasCurrentDetails)
        #expect(psn.requestedPaths.filter(isTrophyRequest).count == 2)

        psn.resetLog()
        await sync.refreshGame("NPWR20188_00")
        #expect(psn.requestedPaths.isEmpty)
    }

    @Test("A session: goals, a trophy found by the check, the end in the journal")
    func sessionFlow() async throws {
        let (sync, store, psn) = try makeSync()
        await sync.sync()
        let clock = TestClock()
        let tracker = SessionTracker(store: store, sync: sync, now: { clock.now })
        var changes = 0
        var celebrated: [Int] = []
        tracker.onChange = { _ in changes += 1 }
        tracker.onEarned = { trophies, _ in celebrated = trophies.map(\.trophyId) }

        await tracker.start(gameId: "NPWR28536_00")
        let session = try #require(tracker.current)
        #expect(session.startProgress == 64)
        #expect(session.startPlaySeconds == 137_525)
        tracker.setGoals([12, 0])
        #expect(tracker.goalTrophies().map(\.trophyId) == [12, 0])

        #expect(await tracker.check().isEmpty)

        psn.diceEarned = true
        clock.advance(600)
        let earned = await tracker.check()
        #expect(earned.map(\.trophyId) == [12])
        #expect(celebrated == [12])
        #expect(session.earnedTrophyIds == [12])
        #expect(session.isGoalDone(12))
        #expect(!session.isGoalDone(0))
        #expect(try store.game("NPWR28536_00")?.progress == 66)

        clock.advance(600)
        await tracker.end()
        #expect(tracker.current == nil)
        #expect(session.endedAt != nil)
        #expect(session.endProgress == 66)
        #expect(session.elapsed(at: clock.now) == 1200)
        #expect(try store.sessions(gameId: "NPWR28536_00").count == 1)
        #expect(try store.runningSession() == nil)
        #expect(changes >= 4)
    }

    @Test("Unreached goals carry over to the next session of the game")
    func goalsCarryOver() async throws {
        let (sync, store, _) = try makeSync()
        await sync.sync()
        let tracker = SessionTracker(store: store, sync: sync)
        await tracker.start(gameId: "NPWR28536_00")
        tracker.setGoals([12, 0])
        tracker.toggleGoal(0)
        await tracker.end()

        await tracker.start(gameId: "NPWR28536_00")
        #expect(tracker.current?.goalTrophyIds == [12])
    }

    @Test("Pauses do not count, and a new game's session ends the old one")
    func pauses() async throws {
        let (sync, store, _) = try makeSync()
        await sync.sync()
        let clock = TestClock()
        let tracker = SessionTracker(store: store, sync: sync, now: { clock.now })
        await tracker.start(gameId: "NPWR28536_00")
        let first = try #require(tracker.current)
        clock.advance(300)
        tracker.pause()
        clock.advance(1000)
        #expect(first.elapsed(at: clock.now) == 300)
        tracker.resume()
        clock.advance(60)
        #expect(first.elapsed(at: clock.now) == 360)
        #expect(first.clockStart == first.startedAt.addingTimeInterval(1000))

        // The same game again: the session goes on, nothing starts over.
        await tracker.start(gameId: "NPWR28536_00")
        #expect(tracker.current === first)
        #expect(first.endedAt == nil)

        var replaced: [String] = []
        var ended = 0
        tracker.onReplaced = { replaced.append($0.sessionId) }
        tracker.onEnded = { _ in ended += 1 }
        await tracker.start(gameId: "NPWR20188_00")
        #expect(first.endedAt != nil)
        #expect(replaced == [first.sessionId])
        #expect(ended == 0)
        #expect(tracker.current?.gameId == "NPWR20188_00")
    }

    @Test("The way to the platinum: the base game, without the platinum itself and the DLC")
    func trophiesToPlatinum() async throws {
        let store = LibraryStore(container: try LibraryStore.makeContainer(inMemory: true))
        let sync = LibrarySync(client: PSNDemo.client(language: "ru-RU"), store: store)
        await sync.sync()
        let games = try store.games()

        // 23 trophies, 17 earned: of the 6 left, one is the DLC's and one the platinum itself.
        let ember = try #require(games.first { $0.name.hasPrefix("Emberfall") })
        #expect(ember.defined.total - ember.earned.total == 6)
        #expect(ember.trophiesToPlatinum == 4)
        // Stored with the trophies; a store older than the field counts it once, the same.
        #expect(ember.baseTrophiesLeft == 4)
        ember.baseTrophiesLeft = nil
        #expect(ember.trophiesToPlatinum == 4)
        try store.countTrophiesLeft()
        #expect(ember.baseTrophiesLeft == 4)
        // Without DLC the game's own counts say it.
        for game in games where !game.hasTrophyGroups && game.definedPlatinum > 0 && !game.isPlatinumEarned {
            let left = game.trophies.count { $0.type != .platinum && !$0.isEarned }
            #expect(game.trophiesToPlatinum == (left > 0 ? left : nil))
        }
        // The platinum is on the shelf: nothing to count to.
        let starwake = try #require(games.first { $0.name == "Starwake" })
        #expect(starwake.trophiesToPlatinum == nil)
    }

    @Test("Notes on a game and a trophy; an empty note goes away")
    func notes() async throws {
        let (sync, store, _) = try makeSync()
        await sync.sync()
        try store.setNote("Кости — до финала!", gameId: "NPWR28536_00", trophyId: 12)
        try store.setNote("Иду на платину летом", gameId: "NPWR28536_00", trophyId: nil)
        #expect(try store.note(gameId: "NPWR28536_00", trophyId: 12)?.text == "Кости — до финала!")
        #expect(try store.note(gameId: "NPWR28536_00", trophyId: nil)?.text == "Иду на платину летом")
        try store.setNote("  ", gameId: "NPWR28536_00", trophyId: 12)
        #expect(try store.note(gameId: "NPWR28536_00", trophyId: 12) == nil)
    }
}

@MainActor
@Suite("Friends")
struct FriendsStoreTests {
    private func make() async throws -> (FriendsSync, LibraryStore, FakePSN, TestClock) {
        let store = LibraryStore(container: try LibraryStore.makeContainer(inMemory: true))
        let psn = FakePSN()
        let client = PSNClient(store: InMemoryTokenStore(validTokens), transport: psn, language: "ru-RU")
        await LibrarySync(client: client, store: store, requestBudget: 60, minimumInterval: 600).sync()
        let clock = TestClock()
        return (FriendsSync(client: client, store: store, now: { clock.now }), store, psn, clock)
    }

    @Test("A refresh keeps the friends, marks the one who hides trophies, and compares shared games")
    func refresh() async throws {
        let (friends, store, _, _) = try await make()
        await friends.refresh()

        #expect(friends.status == .idle)
        #expect(Set(try store.friends().map(\.accountId)) == ["111", "222"])
        #expect(try store.friend("111")?.onlineId == "trophy_hunter")
        #expect(try store.friend("111")?.isHidden == false)
        #expect(try store.friend("222")?.isHidden == true)
        #expect(try store.friendProgress("222").isEmpty)

        // The Vita list is not followed, so it is not shared either.
        let shared = FriendComparison.shared(mine: try store.myProgress(), theirs: try store.friendProgress("111"))
        #expect(Set(shared.keys) == ["NPWR28536_00", "NPWR20188_00"])
    }

    @Test("Within 12 hours nothing is asked; forced, the lists are, the week-old profiles are not")
    func throttle() async throws {
        let (friends, _, psn, clock) = try await make()
        await friends.refresh()

        psn.resetLog()
        clock.advance(3600)
        await friends.refresh()
        #expect(psn.requestedPaths.isEmpty)

        await friends.refresh(force: true)
        #expect(psn.requestedPaths.contains { $0.hasSuffix("/users/111/trophyTitles") })
        #expect(!psn.requestedPaths.contains { $0.hasSuffix("/profiles") })
    }

    @Test("A refresh with nothing new keeps each list's rows and saves once")
    func quietRefresh() async throws {
        let (friends, store, _, clock) = try await make()
        await friends.refresh()
        let rows = Set(try store.context.fetch(FetchDescriptor<FriendTitleRecord>()).map(\.persistentModelID))
        #expect(!rows.isEmpty)
        let saves = store.saves

        clock.advance(3600)
        await friends.refresh(force: true)
        #expect(friends.status == .idle)
        // Updated in place: the same rows, and one save for the whole refresh.
        #expect(Set(try store.context.fetch(FetchDescriptor<FriendTitleRecord>()).map(\.persistentModelID)) == rows)
        #expect(store.saves == saves + 1)
        #expect(store.context.hasChanges == false)
    }

    @Test("A friend who left the list is forgotten with their lists")
    func formerFriend() async throws {
        let (_, store, _, _) = try await make()
        try store.keepFriends(["111", "222"])
        try store.saveFriendTitles([], accountId: "222", at: Date())
        try store.keepFriends(["111"])
        #expect(try store.friend("222") == nil)
        #expect(try store.friendProgress("222").isEmpty)
    }
}
#endif
