#if canImport(SwiftData)
import Foundation
import SwiftData
import Testing
import PSNKit
import PlatinaCore
import PlatinaAssistant
@testable import PlatinaStore

/// The server's walkthrough endpoints as a script.
final class ScriptedWalkthroughs: WalkthroughTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var plansBuilt = 0
    private var chaptersBuilt: [String] = []
    /// Answers the first chapter build with `no_walkthrough`, as a server whose plan expired.
    var forgetPlanOnce = false
    var cachedPlan: Walkthrough?
    /// How the next chapter builds go, in order; then every one brings its steps.
    enum ChapterRun {
        case steps
        /// Works until `release()`: a build of a minute or two.
        case held
        /// The stream ends with nothing in it.
        case empty
        /// The connection breaks half way.
        case dropped
    }
    var chapterRuns: [ChapterRun] = []
    /// The steps the server has ready, and whether it answers at all.
    var cachedSteps: ChapterSteps?
    var isUnreachable = false
    private var held: (() -> Void)?

    /// The held build brings its steps.
    func release() {
        lock.withLock { held }?()
    }

    var builds: (plans: Int, chapters: [String]) { lock.withLock { (plansBuilt, chaptersBuilt) } }

    static func plan(generatedAt: String = "2026-11-23T12:00:00Z") -> Walkthrough {
        Walkthrough(
            gameId: "NPWR28536_00", language: "ru", generatedAt: generatedAt, overview: "Один проход.", playthroughs: 1,
            chapters: [
                .init(id: "c1", title: "Начало", summary: "Культ.", missable: [.init(trophyId: 12, note: "Кости до финала.")], completionTrophyId: 40),
                .init(id: "c2", title: "Лес", summary: "Первый епископ.", trophyIds: [12]),
                .init(id: "c3", title: "Финал", summary: "Последний бой."),
            ],
            cleanup: "Добери кости.",
            sources: [.init(id: "w1", title: "PowerPyx", url: "https://www.powerpyx.com/x/")]
        )
    }

    func walkthrough(_ request: GuideRequest) -> AsyncThrowingStream<WalkthroughStreamEvent, Error> {
        lock.withLock { plansBuilt += 1 }
        return AsyncThrowingStream { continuation in
            continuation.yield(.progress(step: "search"))
            continuation.yield(.walkthrough(Self.plan()))
            continuation.finish()
        }
    }

    func chapter(_ request: ChapterRequest) -> AsyncThrowingStream<WalkthroughStreamEvent, Error> {
        let forget = lock.withLock { () -> Bool in
            if forgetPlanOnce {
                forgetPlanOnce = false
                return true
            }
            chaptersBuilt.append(request.chapterId)
            return false
        }
        let run: ChapterRun = lock.withLock { chapterRuns.isEmpty ? .steps : chapterRuns.removeFirst() }
        let steps = Self.steps(chapterId: request.chapterId)
        return AsyncThrowingStream { continuation in
            continuation.yield(.progress(step: "reading"))
            if forget {
                continuation.yield(.error(code: "no_walkthrough", retryable: false))
                continuation.finish()
                return
            }
            switch run {
            case .steps:
                continuation.yield(.chapter(steps))
                continuation.finish()
            case .held:
                lock.withLock {
                    held = {
                        continuation.yield(.chapter(steps))
                        continuation.finish()
                    }
                }
            case .empty:
                continuation.finish()
            case .dropped:
                continuation.finish(throwing: URLError(.networkConnectionLost))
            }
        }
    }

    static func steps(chapterId: String) -> ChapterSteps {
        ChapterSteps(
            gameId: "NPWR28536_00", language: "ru", chapterId: chapterId,
            walkthroughGeneratedAt: plan().generatedAt, generatedAt: "2026-11-23T12:05:00Z",
            steps: [
                .init(id: "s1", kind: .path, text: "Иди налево."),
                .init(id: "s2", kind: .choice, text: "Сыграй в кости.", trophyIds: [12]),
                .init(id: "s3", kind: .trophy, text: "Шерстополь.", trophyIds: [40], spoiler: true),
            ],
            sources: []
        )
    }

    func cachedWalkthrough(gameId: String, language: String) async throws -> Walkthrough? { cachedPlan }
    func cachedChapter(gameId: String, language: String, chapterId: String) async throws -> ChapterSteps? {
        if isUnreachable { throw URLError(.notConnectedToInternet) }
        return cachedSteps
    }
}

@MainActor
private func makeService(_ server: ScriptedWalkthroughs, consent: AIConsent = .given) async throws -> (WalkthroughService, LibraryStore) {
    let (service, store, _) = try await makeServiceAndSync(server, consent: consent)
    return (service, store)
}

@MainActor
private func makeServiceAndSync(_ server: ScriptedWalkthroughs, consent: AIConsent = .given) async throws -> (WalkthroughService, LibraryStore, LibrarySync) {
    let store = LibraryStore(container: try LibraryStore.makeContainer(inMemory: true))
    let tokens = PSNTokens(accessToken: "a1", accessTokenExpiresAt: Date().addingTimeInterval(3600), refreshToken: "r1", refreshTokenExpiresAt: Date().addingTimeInterval(86_400))
    let client = PSNClient(store: InMemoryTokenStore(tokens), transport: FakePSN(), language: "ru-RU")
    let sync = LibrarySync(client: client, store: store)
    await sync.sync()
    return (WalkthroughService(store: store, transport: server, language: "ru", consent: consent), store, sync)
}

@MainActor
@Suite("Walkthrough on the phone")
struct WalkthroughStoreTests {
    let gameId = "NPWR28536_00"

    @Test("Without the permission no plan and no chapter is built; what the server has ready opens")
    func noConsent() async throws {
        let server = ScriptedWalkthroughs()
        let (service, _) = try await makeService(server, consent: AIConsent { false })
        #expect(await service.build(gameId: "NPWR28536_00") == nil)
        #expect(service.state(for: "NPWR28536_00") == .failed("consent"))

        server.cachedPlan = ScriptedWalkthroughs.plan()
        await service.fetchCached(gameId: "NPWR28536_00")
        #expect(service.walkthrough(for: "NPWR28536_00") != nil)
        #expect(await service.buildChapter(gameId: "NPWR28536_00", chapterId: "c2") == nil)
        #expect(service.state(for: "NPWR28536_00", chapterId: "c2") == .failed("consent"))
        #expect(server.builds.plans == 0)
        #expect(server.builds.chapters.isEmpty)
    }

    @Test("The plan is fetched from the server's cache when there is one, built otherwise, and kept")
    func plan() async throws {
        let server = ScriptedWalkthroughs()
        server.cachedPlan = ScriptedWalkthroughs.plan(generatedAt: "2026-11-20T00:00:00Z")
        let (service, _) = try await makeService(server)
        let cached = await service.walkthroughBuildingIfNeeded(gameId: gameId)
        #expect(cached?.generatedAt == "2026-11-20T00:00:00Z")
        #expect(server.builds.plans == 0)

        let rebuilt = await service.build(gameId: gameId, refresh: true)
        #expect(rebuilt?.generatedAt == "2026-11-23T12:00:00Z")
        #expect(service.walkthrough(for: gameId)?.chapters.count == 3)
        #expect(service.state(for: gameId) == .idle)
    }

    @Test("Where the player is: the earned completion trophy puts the first chapter behind")
    func position() async throws {
        let (service, _) = try await makeService(ScriptedWalkthroughs())
        _ = await service.build(gameId: gameId)
        // Trophy 40 is earned in the fixtures: chapter 1 is done, chapter 2 is now.
        #expect(service.position(gameId: gameId)?.currentChapterId == "c2")
        service.setChapter("c2", done: true, gameId: gameId)
        #expect(service.position(gameId: gameId)?.currentChapterId == "c3")
        service.setCurrentChapter("c1", gameId: gameId)
        #expect(service.position(gameId: gameId)?.currentChapterId == "c1")
        #expect(service.position(gameId: gameId)?.state(of: "c3") == .ahead)
        service.setCurrentChapter(nil, gameId: gameId)
        #expect(service.position(gameId: gameId)?.currentChapterId == "c3")
    }

    @Test("A chapter is built after the plan; ticks are kept, and cleared when it is rebuilt")
    func chapter() async throws {
        let server = ScriptedWalkthroughs()
        let (service, store) = try await makeService(server)
        var reports: [String] = []
        service.onBuild = { isChapter, report in reports.append("\(isChapter ? "chapter" : "plan") \(report)") }
        var ticks = 0
        service.onStepDone = { ticks += 1 }
        let steps = await service.chapterBuildingIfNeeded(gameId: gameId, chapterId: "c2")
        #expect(steps?.steps.count == 3)
        #expect(reports == ["plan requested", "plan ready", "chapter requested", "chapter ready"])
        #expect(server.builds.plans == 1)
        #expect(server.builds.chapters == ["c2"])
        #expect(service.chapter(gameId: gameId, chapterId: "c2")?.steps.first?.text == "Иди налево.")

        let step = try #require(steps?.steps.first)
        #expect(!service.isStepDone(step, gameId: gameId, chapterId: "c2"))
        service.setStep("s1", done: true, gameId: gameId, chapterId: "c2")
        #expect(service.isStepDone(step, gameId: gameId, chapterId: "c2"))
        // Its trophy is earned: done without a tick.
        #expect(service.isStepDone(try #require(steps?.steps.last), gameId: gameId, chapterId: "c2"))
        #expect(try store.walkthroughMarks(gameId: gameId).checkedSteps == ["c2/s1"])

        service.setStep("s1", done: false, gameId: gameId, chapterId: "c2")
        #expect(ticks == 1)
        service.setStep("s1", done: true, gameId: gameId, chapterId: "c2")

        _ = await service.buildChapter(gameId: gameId, chapterId: "c2", refresh: true)
        #expect(try store.walkthroughMarks(gameId: gameId).checkedSteps.isEmpty)
    }

    @Test("A chapter's ticks read the game's progress once, and again after a mark or a save")
    func progressReadOnce() async throws {
        let (service, store) = try await makeService(ScriptedWalkthroughs())
        let steps = try #require(await service.chapterBuildingIfNeeded(gameId: gameId, chapterId: "c2"))
        let before = service.progressReads
        for _ in 0..<3 {
            for step in steps.steps { _ = service.isStepDone(step, gameId: gameId, chapterId: "c2") }
            _ = service.position(gameId: gameId)
            _ = service.collectibles(gameId: gameId)
        }
        #expect(service.progressReads == before + 1)

        // A tick is seen at once, read once.
        service.setStep("s1", done: true, gameId: gameId, chapterId: "c2")
        for step in steps.steps { _ = service.isStepDone(step, gameId: gameId, chapterId: "c2") }
        #expect(service.isStepDone(steps.steps[0], gameId: gameId, chapterId: "c2"))
        #expect(service.progressReads == before + 2)

        // Any save of the store (a sync, a note) is read again.
        try store.setNote("Запомнить", gameId: gameId, trophyId: nil)
        _ = service.position(gameId: gameId)
        #expect(service.progressReads == before + 3)
    }

    @Test("A plan the server lost is built again before the chapter")
    func lostPlan() async throws {
        let server = ScriptedWalkthroughs()
        let (service, _) = try await makeService(server)
        _ = await service.build(gameId: gameId)
        server.forgetPlanOnce = true
        let steps = await service.buildChapter(gameId: gameId, chapterId: "c1")
        #expect(steps != nil)
        #expect(server.builds.plans == 2)
        #expect(server.builds.chapters == ["c1"])
    }

    // The owner's phone, 2026-12-26: the chapter's screen, open for eight seconds, was closed while
    // its steps were being built, and the build was counted as failed with an empty answer.
    @Test("A chapter goes on building when its screen is closed")
    func closedScreen() async throws {
        let server = ScriptedWalkthroughs()
        let (service, _) = try await makeService(server)
        _ = await service.build(gameId: gameId)
        var reports: [BuildReport] = []
        service.onBuild = { _, report in reports.append(report) }
        server.chapterRuns = [.held]

        // The screen's `.task`, which SwiftUI cancels when the screen goes.
        let screen = Task { await service.buildChapter(gameId: gameId, chapterId: "c2") }
        try await until { service.state(for: gameId, chapterId: "c2") == .building(step: "reading") }
        screen.cancel()
        try await Task.sleep(for: .milliseconds(100))
        #expect(service.state(for: gameId, chapterId: "c2") == .building(step: "reading"))

        server.release()
        try await until { service.state(for: gameId, chapterId: "c2") == .idle }
        #expect(service.chapter(gameId: gameId, chapterId: "c2")?.steps.count == 3)
        #expect(server.builds.chapters == ["c2"])
        #expect(reports == [.requested, .ready])
    }

    @Test("Asked for twice, a chapter is built once, and both get it")
    func askedTwice() async throws {
        let server = ScriptedWalkthroughs()
        let (service, _) = try await makeService(server)
        _ = await service.build(gameId: gameId)
        server.chapterRuns = [.held]
        async let first = service.buildChapter(gameId: gameId, chapterId: "c2")
        try await until { service.state(for: gameId, chapterId: "c2") == .building(step: "reading") }
        async let second = service.chapterBuildingIfNeeded(gameId: gameId, chapterId: "c2")
        try await Task.sleep(for: .milliseconds(50))
        server.release()
        let built = await (first, second)
        #expect(built.0?.steps.count == 3)
        #expect(built.1?.steps.count == 3)
        #expect(server.builds.chapters == ["c2"])
    }

    @Test("An empty answer is asked for once more; a second one is a failure, and a retry builds")
    func emptyAnswer() async throws {
        let server = ScriptedWalkthroughs()
        let (service, _) = try await makeService(server)
        _ = await service.build(gameId: gameId)
        var reports: [BuildReport] = []
        service.onBuild = { _, report in reports.append(report) }

        server.chapterRuns = [.empty]
        #expect(await service.buildChapter(gameId: gameId, chapterId: "c2") != nil)
        #expect(server.builds.chapters == ["c2", "c2"])
        #expect(reports == [.requested, .ready])

        reports = []
        server.chapterRuns = [.empty, .empty]
        #expect(await service.buildChapter(gameId: gameId, chapterId: "c3") == nil)
        #expect(service.state(for: gameId, chapterId: "c3") == .failed("no_answer"))
        #expect(reports == [.requested, .failed("no_answer")])

        // The banner's "Tap to retry".
        #expect(await service.buildChapter(gameId: gameId, chapterId: "c3") != nil)
        #expect(service.state(for: gameId, chapterId: "c3") == .idle)
    }

    @Test("A lost connection: the steps the server finished meanwhile, no second build; no network, a failure")
    func lostConnection() async throws {
        let server = ScriptedWalkthroughs()
        let (service, _) = try await makeService(server)
        _ = await service.build(gameId: gameId)
        server.chapterRuns = [.dropped]
        server.cachedSteps = ScriptedWalkthroughs.steps(chapterId: "c2")
        #expect(await service.buildChapter(gameId: gameId, chapterId: "c2") != nil)
        #expect(server.builds.chapters == ["c2"])

        server.chapterRuns = [.dropped]
        server.isUnreachable = true
        #expect(await service.buildChapter(gameId: gameId, chapterId: "c3") == nil)
        #expect(service.state(for: gameId, chapterId: "c3") == .failed("offline"))
        #expect(server.builds.chapters == ["c2", "c3"])
    }

    @Test("A rebuild cut off half way does not take the old steps for the new ones")
    func lostRebuild() async throws {
        let server = ScriptedWalkthroughs()
        let (service, _) = try await makeService(server)
        _ = await service.chapterBuildingIfNeeded(gameId: gameId, chapterId: "c2")
        server.chapterRuns = [.dropped]
        server.cachedSteps = ScriptedWalkthroughs.steps(chapterId: "c2")
        #expect(await service.buildChapter(gameId: gameId, chapterId: "c2", refresh: true) != nil)
        #expect(server.builds.chapters == ["c2", "c2", "c2"])
    }

    /// Waits for what the service does by itself, a few seconds at most.
    private func until(_ isTrue: () -> Bool) async throws {
        for _ in 0..<300 where !isTrue() { try await Task.sleep(for: .milliseconds(10)) }
        #expect(isTrue())
    }

    @Test("Plati's tools: the plan with where the person is, a chapter's steps, marking what was done")
    func tools() async throws {
        let (service, store, sync) = try await makeServiceAndSync(ScriptedWalkthroughs())
        let toolkit = AssistantToolkit(
            store: store, sessions: SessionTracker(store: store, sync: sync),
            guides: GuideService(store: store, transport: nil, language: "ru"), walkthroughs: service
        )

        let plan = await toolkit.execute(name: "get_walkthrough", input: ["game_id": .string(gameId)])
        #expect(plan.value?.value(atPath: "current_chapter.id")?.stringValue == "c2")
        let chapters = try #require(plan.value?["chapters"]?.arrayValue)
        #expect(chapters.compactMap { $0["state"]?.stringValue } == ["done", "current", "ahead"])
        #expect(chapters.first?["missable"]?.arrayValue?.first?["trophy_name"]?.stringValue == "Улыбка фортуны")

        let chapter = await toolkit.execute(name: "get_chapter", input: ["game_id": .string(gameId)])
        #expect(chapter.value?.value(atPath: "chapter.id")?.stringValue == "c2")
        #expect(chapter.value?["next_step_id"]?.stringValue == "s1")
        let steps = try #require(chapter.value?["steps"]?.arrayValue)
        #expect(steps.compactMap { $0["done"]?.boolValue } == [false, false, true])
        #expect(steps.last?["spoiler"]?.boolValue == true)

        let marked = await toolkit.execute(
            name: "set_walkthrough_progress",
            input: ["game_id": .string(gameId), "chapter_id": "c2", "done_step_ids": ["s1", "s2"]]
        )
        #expect(marked.value?["saved"]?.boolValue == true)
        // s3's trophy is earned: every step of the chapter is done, nothing is next in it.
        #expect(marked.value?.value(atPath: "next_step.id")?.stringValue == nil)

        let wrong = await toolkit.execute(name: "set_walkthrough_progress", input: ["game_id": .string(gameId), "chapter_id": "c2", "done_step_ids": ["s9"]])
        #expect(wrong.error?.contains("s9") == true)

        let finished = await toolkit.execute(name: "set_walkthrough_progress", input: ["game_id": .string(gameId), "chapter_id": "c2", "chapter_done": true])
        #expect(finished.value?.value(atPath: "current_chapter.id")?.stringValue == "c3")

        let game = await toolkit.execute(name: "get_game", input: ["game_id": .string(gameId)])
        #expect(game.value?.value(atPath: "walkthrough.current_chapter.id")?.stringValue == "c3")
    }

    @Test("Display tools become checked cards; a wrong id is an error the model can fix")
    func cards() async throws {
        let (service, store, sync) = try await makeServiceAndSync(ScriptedWalkthroughs())
        let base = AssistantToolkit(
            store: store, sessions: SessionTracker(store: store, sync: sync),
            guides: GuideService(store: store, transport: nil, language: "ru"), walkthroughs: service
        )
        let toolkit = ThreadToolkit(base: base)

        let early = await toolkit.execute(name: "show_checklist", input: ["game_id": .string(gameId), "chapter_id": "c2", "step_ids": ["s1"]])
        #expect(early.error?.contains("get_walkthrough") == true)

        _ = await service.chapterBuildingIfNeeded(gameId: gameId, chapterId: "c2")
        let shown = await toolkit.execute(name: "show_checklist", input: ["game_id": .string(gameId), "chapter_id": "c2", "step_ids": ["s1", "s2"]])
        #expect(shown.value?["shown"]?.boolValue == true)
        let wrong = await toolkit.execute(name: "show_step", input: ["game_id": .string(gameId), "chapter_id": "c2", "step_id": "s7"])
        #expect(wrong.error?.contains("s7") == true)
        _ = await toolkit.execute(name: "show_trophies", input: ["game_id": .string(gameId), "trophy_ids": [12, 40]])
        _ = await toolkit.execute(name: "show_warning", input: ["kind": "point_of_no_return", "text": "Дальше не вернуться."])
        _ = await toolkit.execute(name: "suggest_replies", input: ["replies": ["Готово"]])
        _ = await toolkit.execute(name: "suggest_replies", input: ["replies": ["Готово", "Дальше"]])
        let bad = await toolkit.execute(name: "show_trophies", input: ["game_id": .string(gameId), "trophy_ids": [999]])
        #expect(bad.error != nil)

        #expect(toolkit.cards == [
            .checklist(gameId: gameId, chapterId: "c2", stepIds: ["s1", "s2"]),
            .trophies(gameId: gameId, trophyIds: [12, 40]),
            .warning(kind: "point_of_no_return", title: nil, text: "Дальше не вернуться."),
            .replies(["Готово", "Дальше"]),
        ])
        // The other tools still reach the toolkit.
        let game = await toolkit.execute(name: "get_game", input: ["game_id": .string(gameId)])
        #expect(game.value?.value(atPath: "game.id")?.stringValue == gameId)
        // Without a chat to draw in, a display tool says so.
        #expect(await base.execute(name: "show_warning", input: ["kind": "other", "text": "x"]).error != nil)

        // Kept with the message, and read back; a message kept before cards still reads.
        let message = ChatMessage(role: .assistant, text: "", date: Date(timeIntervalSince1970: 0), cards: toolkit.cards)
        let decoded = try JSONDecoder().decode(ChatMessage.self, from: JSONEncoder().encode(message))
        #expect(decoded == message)
        #expect(decoded.replies == ["Готово", "Дальше"])
        let old = #"{"id":"m1","role":"assistant","text":"Привет","date":0,"failed":false}"#
        #expect(try JSONDecoder().decode(ChatMessage.self, from: Data(old.utf8)).cards.isEmpty)
    }

    @Test("Marks from two devices are read together and become one record")
    func duplicates() async throws {
        let (_, store) = try await makeService(ScriptedWalkthroughs())
        let first = WalkthroughProgressRecord(gameId: gameId, updatedAt: Date(timeIntervalSince1970: 1))
        first.checkedSteps = ["c1/s1"]
        let second = WalkthroughProgressRecord(gameId: gameId, updatedAt: Date(timeIntervalSince1970: 2))
        second.doneChapters = ["c1"]
        second.currentChapter = "c2"
        store.context.insert(first)
        store.context.insert(second)
        try store.context.save()

        let marks = try store.walkthroughMarks(gameId: gameId)
        #expect(marks == WalkthroughMarks(checkedSteps: ["c1/s1"], doneChapters: ["c1"], currentChapter: "c2"))
        try store.updateWalkthroughMarks(gameId: gameId) { $0.checkedSteps.insert("c2/s1") }
        let records = try store.context.fetch(FetchDescriptor<WalkthroughProgressRecord>())
        #expect(records.count == 1)
        #expect(records.first?.checkedSteps == ["c1/s1", "c2/s1"])
    }
}
#endif
