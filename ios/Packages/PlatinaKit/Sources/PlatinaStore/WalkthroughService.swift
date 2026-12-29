#if canImport(SwiftData)
import Foundation
import Observation
import SwiftData
import os
import PlatinaAssistant

private let log = Logger(subsystem: "dakacom.Platina", category: "Plati")

/// The walkthrough "by the hand" (docs/assistant.md §8, docs/domains/plati.md): a game's chapters,
/// then each chapter's steps, each the stored copy first, then the server's cache (free), then a
/// build (a minute or two, and money: it runs when the person or Plati asks for it). Where the
/// player is comes from their trophies and their own marks (`WalkthroughProgressRecord`).
///
/// A build is the service's, not the screen's: it goes on when the screen that asked is closed
/// (SwiftUI cancels a screen's `.task`), and whoever asks meanwhile waits for the same one.
@MainActor
@Observable
public final class WalkthroughService {
    public enum BuildState: Equatable {
        case idle
        /// `start`, `search`, `reading`, `writing`.
        case building(step: String)
        case failed(String)
    }

    /// Build states by game (`NPWR…`) and by chapter (`NPWR…/c3`).
    public private(set) var states: [String: BuildState] = [:]
    /// Bumped on every stored plan, chapter or mark, so views redraw.
    public private(set) var revision = 0

    private let store: LibraryStore
    private let transport: (any WalkthroughTransport)?
    private let consent: AIConsent
    private let language: String
    private let now: () -> Date
    /// Called after a plan, a chapter or a mark changes: the Live Activity's step follows.
    @ObservationIgnored public var onChange: (() -> Void)?
    /// Called as a build of a plan (`isChapter` false) or a chapter's steps starts and ends.
    @ObservationIgnored public var onBuild: ((_ isChapter: Bool, BuildReport) -> Void)?
    /// Called when a step is marked done.
    @ObservationIgnored public var onStepDone: (() -> Void)?
    /// The builds under way, by the keys of `states`.
    @ObservationIgnored private var planBuilds: [String: Task<Walkthrough?, Never>] = [:]
    @ObservationIgnored private var chapterBuilds: [String: Task<ChapterSteps?, Never>] = [:]
    @ObservationIgnored private var plans: [String: Walkthrough] = [:]
    @ObservationIgnored private var chapters: [String: ChapterSteps] = [:]
    /// Games with no stored plan, and the revision that found none: a game's screen asks on every
    /// pass, and a fetch each time found nothing again.
    @ObservationIgnored private var missingPlans: [String: Int] = [:]
    /// Each game's progress, read once per change (a mark, a save of the store): asking for every
    /// step of a chapter read the earned trophies and the marks again, step by step, and a ✓ took
    /// hundreds of fetches.
    @ObservationIgnored private var progressByGame: [String: GameProgress] = [:]
    /// How many times a game's progress was read from the store: the tests' count.
    @ObservationIgnored private(set) var progressReads = 0

    private struct GameProgress {
        let earned: Set<Int>
        let marks: WalkthroughMarks
        let position: WalkthroughPosition?
        let revision: Int
        let saves: Int
    }

    public init(
        store: LibraryStore, transport: (any WalkthroughTransport)?, language: String, consent: AIConsent = .given,
        now: @escaping () -> Date = { Date() }
    ) {
        self.store = store
        self.consent = consent
        self.transport = transport
        self.language = language
        self.now = now
    }

    public var isAvailable: Bool { transport != nil }

    public func state(for gameId: String) -> BuildState { states[gameId] ?? .idle }
    public func state(for gameId: String, chapterId: String) -> BuildState { states["\(gameId)/\(chapterId)"] ?? .idle }

    // MARK: Reading

    /// The stored plan of a game, if any.
    public func walkthrough(for gameId: String) -> Walkthrough? {
        _ = revision
        if let plan = plans[gameId] { return plan }
        if missingPlans[gameId] == revision { return nil }
        let key = "\(gameId):\(language)"
        var descriptor = FetchDescriptor<WalkthroughRecord>(predicate: #Predicate { $0.key == key })
        descriptor.fetchLimit = 1
        guard let record = try? store.context.fetch(descriptor).first,
              let plan = try? JSONDecoder().decode(Walkthrough.self, from: record.json) else {
            missingPlans[gameId] = revision
            return nil
        }
        plans[gameId] = plan
        return plan
    }

    /// A chapter's stored steps, if built against the stored plan.
    public func chapter(gameId: String, chapterId: String) -> ChapterSteps? {
        _ = revision
        guard let plan = walkthrough(for: gameId) else { return nil }
        let memoryKey = "\(gameId)/\(chapterId)"
        if let steps = chapters[memoryKey], steps.walkthroughGeneratedAt == plan.generatedAt { return steps }
        let key = "\(gameId):\(language):\(chapterId)"
        var descriptor = FetchDescriptor<ChapterRecord>(predicate: #Predicate { $0.key == key })
        descriptor.fetchLimit = 1
        guard let record = try? store.context.fetch(descriptor).first,
              let steps = try? JSONDecoder().decode(ChapterSteps.self, from: record.json),
              steps.walkthroughGeneratedAt == plan.generatedAt else { return nil }
        chapters[memoryKey] = steps
        return steps
    }

    /// A game's earned trophies, marks and position, as of the last mark and the last save.
    private func progress(of gameId: String) -> GameProgress {
        if let cached = progressByGame[gameId], cached.revision == revision, cached.saves == store.saves { return cached }
        let earned = (try? store.earnedTrophyIds(gameId: gameId)) ?? []
        let marks = (try? store.walkthroughMarks(gameId: gameId)) ?? WalkthroughMarks()
        let position = walkthrough(for: gameId).map { WalkthroughPosition(walkthrough: $0, earned: earned, marks: marks) }
        let fresh = GameProgress(earned: earned, marks: marks, position: position, revision: revision, saves: store.saves)
        progressByGame[gameId] = fresh
        progressReads += 1
        return fresh
    }

    /// The person's marks in a game's walkthrough.
    public func marks(gameId: String) -> WalkthroughMarks {
        _ = revision
        return progress(of: gameId).marks
    }

    /// Where the player is: from the plan, their earned trophies and their marks.
    public func position(gameId: String) -> WalkthroughPosition? {
        progress(of: gameId).position
    }

    /// Whether a step counts as done now.
    public func isStepDone(_ step: ChapterSteps.Step, gameId: String, chapterId: String) -> Bool {
        let current = progress(of: gameId)
        let state = current.position?.state(of: chapterId) ?? .ahead
        return WalkthroughPosition.isStepDone(
            step, chapterId: chapterId, earned: current.earned, marks: current.marks, chapterState: state
        )
    }

    /// The step to do now in a game: its current chapter's first step not done, if the steps are
    /// built.
    public func currentStep(gameId: String) -> (chapter: Walkthrough.Chapter, step: ChapterSteps.Step)? {
        guard let plan = walkthrough(for: gameId),
              let chapterId = position(gameId: gameId)?.currentChapterId,
              let chapter = plan.chapter(chapterId),
              let steps = self.chapter(gameId: gameId, chapterId: chapterId),
              let step = steps.steps.first(where: { !isStepDone($0, gameId: gameId, chapterId: chapterId) }) else { return nil }
        return (chapter, step)
    }

    /// The game's collectibles found of how many, per kind; with `chapterId`, that chapter's
    /// alone. Steps not built yet count as not found, but a kind PSN counts itself (the counter of
    /// its trophy) shows at least PSN's number; that counter is the whole game's, never a chapter's.
    public func collectibles(gameId: String, chapterId: String? = nil) -> [CollectibleTally] {
        guard let plan = walkthrough(for: gameId) else { return [] }
        let chapters = plan.chapters.filter { chapterId == nil || $0.id == chapterId }
        let scope = Walkthrough(
            gameId: plan.gameId, language: plan.language, generatedAt: plan.generatedAt, overview: plan.overview,
            playthroughs: plan.playthroughs, chapters: chapters, cleanup: plan.cleanup, sources: plan.sources
        )
        let built = chapters.compactMap { chapter(gameId: gameId, chapterId: $0.id) }
        let current = progress(of: gameId)
        let counters = chapterId == nil ? (try? store.trophyCounters(gameId: gameId)) ?? [] : []
        return CollectibleTally.tally(
            plan: scope, chapters: built, earned: current.earned, marks: current.marks, counters: counters
        )
    }

    // MARK: Fetching and building

    /// The server's cached plan, if someone already built it: free, so a game's screen asks.
    public func fetchCached(gameId: String) async {
        guard walkthrough(for: gameId) == nil, let transport else { return }
        if let plan = try? await transport.cachedWalkthrough(gameId: gameId, language: language) {
            save(plan)
        }
    }

    /// The server's cached steps of a chapter, if someone already built them.
    public func fetchCachedChapter(gameId: String, chapterId: String) async {
        guard chapter(gameId: gameId, chapterId: chapterId) == nil, walkthrough(for: gameId) != nil, let transport else { return }
        if let steps = try? await transport.cachedChapter(gameId: gameId, language: language, chapterId: chapterId) {
            save(steps)
        }
    }

    /// Builds (or rebuilds) a game's plan on the server and stores it.
    @discardableResult
    public func build(gameId: String, refresh: Bool = false) async -> Walkthrough? {
        if let running = planBuilds[gameId] { return await running.value }
        let task = Task {
            defer { planBuilds[gameId] = nil }
            return await buildPlan(gameId: gameId, refresh: refresh)
        }
        planBuilds[gameId] = task
        return await task.value
    }

    /// Builds (or rebuilds) a chapter's steps; the plan first if there is none.
    @discardableResult
    public func buildChapter(gameId: String, chapterId: String, refresh: Bool = false) async -> ChapterSteps? {
        let key = "\(gameId)/\(chapterId)"
        if let running = chapterBuilds[key] { return await running.value }
        let task = Task {
            defer { chapterBuilds[key] = nil }
            return await buildSteps(gameId: gameId, chapterId: chapterId, refresh: refresh)
        }
        chapterBuilds[key] = task
        return await task.value
    }

    private func buildPlan(gameId: String, refresh: Bool) async -> Walkthrough? {
        guard let transport, let game = guideGame(gameId) else { return nil }
        guard isAllowed(key: gameId) else { return nil }
        let old = walkthrough(for: gameId)?.generatedAt
        states[gameId] = .building(step: "start")
        onBuild?(false, .requested)
        let request = GuideRequest(language: language, refresh: refresh, game: game)
        let outcome = await run(key: gameId) {
            transport.walkthrough(request)
        } finished: {
            guard let plan = try await transport.cachedWalkthrough(gameId: gameId, language: language), plan.generatedAt != old else { return nil }
            return .walkthrough(plan)
        }
        if case .walkthrough(let plan)? = outcome {
            save(plan)
            onBuild?(false, .ready)
            return plan
        }
        reportFailure(key: gameId, isChapter: false)
        return nil
    }

    private func buildSteps(gameId: String, chapterId: String, refresh: Bool) async -> ChapterSteps? {
        guard let transport, let game = guideGame(gameId) else { return nil }
        let key = "\(gameId)/\(chapterId)"
        guard isAllowed(key: key) else { return nil }
        if walkthrough(for: gameId) == nil, await walkthroughBuildingIfNeeded(gameId: gameId) == nil { return nil }
        let old = chapter(gameId: gameId, chapterId: chapterId)?.generatedAt
        states[key] = .building(step: "start")
        onBuild?(true, .requested)
        let request = ChapterRequest(language: language, refresh: refresh, game: game, chapterId: chapterId)
        func ask() async -> WalkthroughStreamEvent? {
            await run(key: key) {
                transport.chapter(request)
            } finished: {
                guard let steps = try await transport.cachedChapter(gameId: gameId, language: language, chapterId: chapterId),
                      steps.generatedAt != old else { return nil }
                return .chapter(steps)
            }
        }
        var outcome = await ask()
        if case .error("no_walkthrough", _)? = outcome {
            // The server's plan expired before ours: build it there again, then the chapter.
            states[key] = .building(step: "start")
            guard await build(gameId: gameId, refresh: true) != nil else {
                states[key] = .failed("no_walkthrough")
                reportFailure(key: key, isChapter: true)
                return nil
            }
            outcome = await ask()
        }
        if case .chapter(let steps)? = outcome {
            if refresh { clearChecks(gameId: gameId, chapterId: chapterId) }
            save(steps)
            onBuild?(true, .ready)
            return steps
        }
        reportFailure(key: key, isChapter: true)
        return nil
    }

    /// The plan, from the store, the server's cache, or built: what Plati's `get_walkthrough` asks.
    public func walkthroughBuildingIfNeeded(gameId: String) async -> Walkthrough? {
        if let plan = walkthrough(for: gameId) { return plan }
        await fetchCached(gameId: gameId)
        if let plan = walkthrough(for: gameId) { return plan }
        return await build(gameId: gameId)
    }

    /// A chapter's steps, from the store, the server's cache, or built: Plati's `get_chapter`.
    public func chapterBuildingIfNeeded(gameId: String, chapterId: String) async -> ChapterSteps? {
        if let steps = chapter(gameId: gameId, chapterId: chapterId) { return steps }
        guard await walkthroughBuildingIfNeeded(gameId: gameId) != nil else { return nil }
        await fetchCachedChapter(gameId: gameId, chapterId: chapterId)
        if let steps = chapter(gameId: gameId, chapterId: chapterId) { return steps }
        return await buildChapter(gameId: gameId, chapterId: chapterId)
    }

    // MARK: Marks

    public func setStep(_ stepId: String, done: Bool, gameId: String, chapterId: String) {
        mark(gameId: gameId) { marks in
            let key = WalkthroughMarks.stepKey(chapterId: chapterId, stepId: stepId)
            if done { marks.checkedSteps.insert(key) } else { marks.checkedSteps.remove(key) }
        }
        if done { onStepDone?() }
    }

    public func setChapter(_ chapterId: String, done: Bool, gameId: String) {
        mark(gameId: gameId) { marks in
            if done {
                marks.doneChapters.insert(chapterId)
                if marks.currentChapter == chapterId { marks.currentChapter = nil }
            } else {
                marks.doneChapters.remove(chapterId)
            }
        }
    }

    /// The chapter the player says they are on; nil: worked out from trophies and marks.
    public func setCurrentChapter(_ chapterId: String?, gameId: String) {
        mark(gameId: gameId) { marks in
            marks.currentChapter = chapterId
            if let chapterId { marks.doneChapters.remove(chapterId) }
        }
    }

    // MARK: Private

    /// The failure of a build the person has not allowed (`AIConsent`): nothing was asked, and the
    /// screen says where to allow it.
    public static let noConsent = "consent"

    private func isAllowed(key: String) -> Bool {
        if consent.isGiven { return true }
        states[key] = .failed(Self.noConsent)
        return false
    }

    private func mark(gameId: String, _ change: (inout WalkthroughMarks) -> Void) {
        try? store.updateWalkthroughMarks(gameId: gameId, at: now(), change)
        revision += 1
        onChange?()
    }

    /// A rebuilt chapter's steps are new: the old ticks would land on the wrong ones.
    private func clearChecks(gameId: String, chapterId: String) {
        mark(gameId: gameId) { marks in
            marks.checkedSteps = marks.checkedSteps.filter { !$0.hasPrefix("\(chapterId)/") }
        }
    }

    private func guideGame(_ gameId: String) -> GuideRequest.Game? {
        guard let game = try? store.game(gameId) else { return nil }
        return GuideRequest.Game(record: game)
    }

    private func reportFailure(key: String, isChapter: Bool) {
        if case .failed(let code)? = states[key] { onBuild?(isChapter, .failed(code)) }
    }

    /// Runs a build to its end. When the connection breaks half way (iOS froze the app behind
    /// another one, the network went) or the answer comes empty, the server is asked for what it
    /// `finished` meanwhile, and if there is nothing, for the build once more. No answer to that
    /// either: the failure stands, and the screen offers a retry.
    private func run(
        key: String,
        stream: () -> AsyncThrowingStream<WalkthroughStreamEvent, Error>,
        finished: @MainActor () async throws -> WalkthroughStreamEvent?
    ) async -> WalkthroughStreamEvent? {
        if let outcome = await follow(stream(), key: key) { return outcome }
        guard case .failed(let code)? = states[key], Self.interruptions.contains(code) else { return nil }
        states[key] = .building(step: "start")
        do {
            if let ready = try await finished() {
                states[key] = .idle
                return ready
            }
        } catch {
            states[key] = .failed(code)
            return nil
        }
        return await follow(stream(), key: key)
    }

    /// The codes of a build cut off before its end, not refused.
    private static let interruptions: Set<String> = ["offline", "timeout", noAnswer]
    /// The stream ended with neither a result nor an error. Not the server's `no_result`: there
    /// the model wrote nothing.
    private static let noAnswer = "no_answer"

    /// Follows a build's stream, keeping its state; returns how it ended, nil when it broke off.
    private func follow(_ stream: AsyncThrowingStream<WalkthroughStreamEvent, Error>, key: String) async -> WalkthroughStreamEvent? {
        do {
            for try await event in stream {
                switch event {
                case .progress(let step):
                    states[key] = .building(step: step)
                case .walkthrough, .chapter:
                    states[key] = .idle
                    return event
                case .error(let code, _):
                    log.error("walkthrough \(key, privacy: .public): the server's error \(code, privacy: .public)")
                    states[key] = .failed(code)
                    return event
                }
            }
            log.error("walkthrough \(key, privacy: .public): the stream ended without a result")
            states[key] = .failed(Self.noAnswer)
        } catch {
            let code = Self.code(error)
            log.error("walkthrough \(key, privacy: .public): \(code, privacy: .public) (\(String(describing: error), privacy: .public))")
            states[key] = .failed(code)
        }
        return nil
    }

    /// A failure as a short code the screens explain: the server's own, or the connection's.
    static func code(_ error: any Error) -> String {
        if let error = error as? AssistantServerError {
            switch error {
            case .notConfigured: return "not_configured"
            case .invalidRequest: return "invalid_request"
            case .quotaExceeded: return "quota"
            case .proRequired: return "pro"
            case .regionUnavailable: return "region_unavailable"
            case .disabled: return "disabled"
            case .consentRequired: return noConsent
            case .attestation: return "attest"
            case .http(let status): return "http_\(status)"
            }
        }
        if let error = error as? URLError {
            return error.code == .timedOut ? "timeout" : "offline"
        }
        return "unknown"
    }

    private func save(_ plan: Walkthrough) {
        guard let data = try? JSONEncoder().encode(plan) else { return }
        let key = "\(plan.gameId):\(language)"
        var descriptor = FetchDescriptor<WalkthroughRecord>(predicate: #Predicate { $0.key == key })
        descriptor.fetchLimit = 1
        if let record = try? store.context.fetch(descriptor).first {
            record.json = data
            record.fetchedAt = now()
        } else {
            store.context.insert(WalkthroughRecord(gameId: plan.gameId, language: language, json: data, fetchedAt: now()))
        }
        try? store.context.save()
        plans[plan.gameId] = plan
        // A new plan: the chapters kept in memory may belong to the old one.
        chapters = chapters.filter { !$0.key.hasPrefix("\(plan.gameId)/") }
        revision += 1
        onChange?()
    }

    private func save(_ steps: ChapterSteps) {
        guard let data = try? JSONEncoder().encode(steps) else { return }
        let key = "\(steps.gameId):\(language):\(steps.chapterId)"
        var descriptor = FetchDescriptor<ChapterRecord>(predicate: #Predicate { $0.key == key })
        descriptor.fetchLimit = 1
        if let record = try? store.context.fetch(descriptor).first {
            record.json = data
            record.fetchedAt = now()
        } else {
            store.context.insert(ChapterRecord(gameId: steps.gameId, language: language, chapterId: steps.chapterId, json: data, fetchedAt: now()))
        }
        try? store.context.save()
        chapters["\(steps.gameId)/\(steps.chapterId)"] = steps
        revision += 1
        onChange?()
    }
}

extension GuideRequest.Game {
    /// A stored game with its trophies, as the server's builds take it.
    init(record game: GameRecord) {
        self.init(
            npCommunicationId: game.id,
            name: game.name,
            platform: game.platform,
            trophySetVersion: game.trophySetVersion,
            trophies: game.trophies.sorted { $0.trophyId < $1.trophyId }.map {
                GuideRequest.Game.Trophy(
                    id: $0.trophyId, name: $0.name, detail: $0.detail, type: $0.typeRaw,
                    hidden: $0.isHidden, groupId: $0.groupId
                )
            }
        )
    }
}
#endif
