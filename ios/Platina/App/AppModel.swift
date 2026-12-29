import Foundation
import Observation
import SwiftData
import PSNKit
import PlatinaCore
import PlatinaStore
import PlatinaAssistant
import PlatinaShared

/// The app's session: signed in to PSN or not, the client, the store and the sync.
@MainActor
@Observable
final class AppModel {
    enum Phase: Equatable {
        case launching
        case signedOut
        case signedIn
    }

    private(set) var phase: Phase = .launching
    /// Why the person was signed out, shown once on the sign-in screen.
    var signOutReason: String?

    let client: PSNClient
    let store: LibraryStore
    let sync: LibrarySync
    let sessions: SessionTracker
    let assistant: AssistantService
    let gameHelp: GameHelpService
    /// The person's PSN friends and their progress in shared games.
    let friends: FriendsSync
    /// Any game of the PlayStation Store: the Games tab's search and a store game's card.
    let catalog: CatalogService
    /// Stratege's hours and difficulty of the platinums to chase: "quick platinums", Plati's advice.
    let estimates: PlatinumEstimateService
    /// Trophy notifications from Plati's server, the app closed or not (docs/assistant.md §9).
    let alerts = TrophyAlerts.shared
    /// Platina Pro, the subscription: lifts Plati's free limits on the server.
    let pro: ProStore

    /// The session screen is open.
    var isShowingSession = false
    /// The game of the library that runs on the console now, by the last look at it.
    private(set) var runningGameId: String?
    /// What was played since the person last had the journal on the screen, for the path's card.
    private(set) var sinceLastTime: SinceLastTime?
    // The full-screen steps of a game (path)
    var stepsGameId: String?
    /// The game to show on the path, asked for from outside the app.
    private(set) var pathRequest: PathRequest?
    /// The app is on screen; when it is not, new trophies become notifications.
    var isActive = true
    /// A session that just ended, for its summary sheet.
    var endedSession: PlaySessionRecord?
    /// Trophies earned during the session that the screen has not celebrated yet.
    private(set) var celebration: Celebration?

    /// The game played last since the last time: everything found in it, as one line.
    struct SinceLastTime: Equatable {
        /// The latest session, where the note "where I stopped" goes.
        let sessionId: String
        let gameId: String
        let seconds: Double
        let trophyNames: [String]
    }

    struct PathRequest: Equatable {
        let gameId: String
        let id = UUID()
        let at = Date()

        /// Asked just now, not left from before a sign-out.
        var isFresh: Bool { Date().timeIntervalSince(at) < 60 }
    }

    struct Celebration: Equatable {
        let id = UUID()
        let trophyNames: [String]
        let isPlatinum: Bool
    }

    /// A platinum just earned, until its moment is on the screen (PlatinumMoment.swift).
    private(set) var platinumMoment: PlatinumMoment?
    /// The game whose picture to share, chosen on its platinum's moment.
    var sharedGame: GameRecord?

    private let liveActivity = SessionLiveActivityController()
    /// Lets a build of Plati's finish when the person leaves the app.
    private let buildTime = BuildBackgroundTime()

    init(container: ModelContainer, client: PSNClient? = nil) {
        let client = client ?? PSNClient(
            store: KeychainTokenStore(service: "dakacom.Platina.psn"),
            transport: URLSessionTransport(),
            language: AppLanguage.psnLanguage
        )
        self.client = client
        let pro = ProStore()
        self.pro = pro
        let store = LibraryStore(container: container)
        self.store = store
        sync = LibrarySync(client: client, store: store)
        sessions = SessionTracker(store: store, sync: sync)
        // Game Help is a PS5 feature: PS4 games are never asked.
        let gameHelp = GameHelpService(client: client) { gameId in
            (try? store.game(gameId))?.isPS4 != true
        }
        self.gameHelp = gameHelp
        friends = FriendsSync(client: client, store: store)
        let lookupClient = ScreenshotDemo.isOn ? nil : AssistantConfig.serverURL.map { CatalogLookupClient(baseURL: $0) }
        catalog = CatalogService(client: client, store: store, lookupClient: lookupClient)
        estimates = PlatinumEstimateService(store: store, client: lookupClient)
        assistant = AssistantService(
            store: store,
            sessions: sessions,
            transport: Self.assistantTransport(subscription: pro.subscription),
            language: AppLanguage.code,
            consent: .stored,
            gameHelp: gameHelp
        )
        sync.onError = { [weak self] error in
            // iOS's refresh in the background without a network is not an error anyone met.
            if self?.isActive == true, error != .sessionExpired, error != .notSignedIn {
                ProductAnalytics.shared.error(.sync, error)
            }
            self?.handle(error)
        }
        friends.onError = { [weak self] error in
            self?.handle(error)
        }
        catalog.onError = { [weak self] error in
            self?.handle(error)
        }
        sync.onNewTrophies = { [weak self] trophies in
            // With the server's notifications on, they already told: no second one.
            guard let self, !isActive, !alerts.isOn else { return }
            BackgroundRefresh.notify(trophies)
        }
        sync.onSynced = { [weak self] in
            guard let self else { return }
            ProductAnalytics.shared.captureOnce(.libraryLoaded)
            writeWidgets()
            SpotlightIndex.update(store: store)
            Task { await self.estimates.refresh() }
        }
        sessions.onChange = { [weak self] session in
            self?.updateLiveActivity(session)
            self?.writeWidgets()
        }
        sessions.onEarned = { [weak self] trophies, _ in
            self?.celebrate(trophies)
        }
        sessions.onEnded = { [weak self] session in
            guard let self else { return }
            endedSession = session
            dismissSinceLastTime()
        }
        // By themselves, sessions start and end quietly: no sheet. Plati plans and sums up on a tap:
        // a request for every evening would spend the person's free limit.
        sessions.onStarted = { [weak self] _ in
            ProductAnalytics.shared.capture(.sessionStarted)
            // The last time gives way to the game that runs now.
            self?.dismissSinceLastTime()
        }
        sessions.onEndedByItself = { [weak self] _ in
            self?.isShowingSession = false
            self?.refreshSinceLastTime()
        }
        sync.onJournaled = { [weak self] _ in
            self?.refreshSinceLastTime()
        }
        // The walkthrough's step to do now follows every tick: on the Live Activity too.
        assistant.walkthroughs.onChange = { [weak self] in
            guard let self else { return }
            updateLiveActivity(sessions.current)
            writeWidgets()
        }
        reportAssistant()
        // The Live Activity's ✓ and Siri (docs/archive/plans/2026-11-20-stages.md, stage 8).
        StepIntentHandler.complete = { [weak self] gameId, chapterId, stepId in
            self?.assistant.walkthroughs.setStep(stepId, done: true, gameId: gameId, chapterId: chapterId)
        }
        // The Control Center's button, the lock screen's and the Action button's: the step to do now.
        SessionIntentHandler.start = { [weak self] in
            guard let self, let gameId = nextSessionGameId() else { return }
            openNext(in: gameId)
        }
        PlatiVoice.current = { [weak self] in
            guard let self, let found = stepToDo() else { return nil }
            return Self.line(found.chapter, found.step)
        }
        PlatiVoice.completeCurrent = { [weak self] in
            guard let self, let found = stepToDo() else { return nil }
            assistant.walkthroughs.setStep(found.step.id, done: true, gameId: found.gameId, chapterId: found.chapter.id)
            guard let next = stepToDo() else { return String(localized: "intent.completeCurrent.chapterDone") }
            return String(localized: "intent.completeCurrent.next \(Self.line(next.chapter, next.step))")
        }
        // A session left running by an earlier launch: its activity shows it again.
        updateLiveActivity(sessions.current)
    }

    /// Plati's work for the anonymous statistics (docs/domains/analytics.md): that it was asked,
    /// answered or built something, never about which game or what was said.
    private func reportAssistant() {
        let analytics = ProductAnalytics.shared
        assistant.onTurn = { isGame, turn in
            let place: ProductEvent.PlatiPlace = isGame ? .game : .general
            switch turn {
            case .asked(let hasPhoto):
                analytics.capture(.platiMessage(place, hasPhoto: hasPhoto))
            case .answered:
                analytics.capture(.platiAnswer(place, result: "answered"))
            case .failed(let code):
                analytics.capture(.platiAnswer(place, result: code))
                // The free limit is the plan at work and a permission taken back is the person's
                // choice, not a failure.
                if code != "pro", code != WalkthroughService.noConsent { analytics.error(.plati, reason: code) }
            }
        }
        func report(_ kind: ProductEvent.GuideKind, _ step: BuildReport) {
            switch step {
            case .requested:
                buildTime.began()
                analytics.capture(.guideRequested(kind))
            case .ready:
                buildTime.ended()
                analytics.capture(.guideReady(kind))
            case .failed(let code):
                buildTime.ended()
                analytics.capture(.guideFailed(kind, reason: code))
            }
        }
        assistant.guides.onBuild = { report(.guide, $0) }
        assistant.walkthroughs.onBuild = { isChapter, step in report(isChapter ? .chapter : .walkthrough, step) }
        assistant.walkthroughs.onStepDone = { analytics.capture(.stepDone) }
    }

    // MARK: From outside the app

    /// What to do next in a game: its steps, or its path where nobody has built them (the steps'
    /// screen would be empty).
    private func openNext(in gameId: String) {
        if assistant.walkthroughs.walkthrough(for: gameId) != nil {
            isShowingSession = false
            endedSession = nil
            stepsGameId = gameId
        } else {
            pathRequest = PathRequest(gameId: gameId)
        }
    }

    /// A tap on a widget or the Live Activity.
    func open(_ link: WidgetLink) {
        guard phase != .signedOut else { return }
        switch link {
        case .game(let gameId):
            alerts.open(gameId: gameId)
        case .trophy(let gameId, let trophyId):
            alerts.open(gameId: gameId, trophyKey: TrophyRecord.key(gameId: gameId, trophyId: trophyId))
        case .steps(let gameId):
            openNext(in: gameId)
        case .session:
            stepsGameId = nil
            endedSession = nil
            isShowingSession = sessions.isRunning
        }
    }

    // MARK: Walkthrough

    /// The walkthrough step to do now: in the running session's game, or else in the game played
    /// last that has one.
    func stepToDo() -> (gameId: String, chapter: Walkthrough.Chapter, step: ChapterSteps.Step)? {
        let walkthroughs = assistant.walkthroughs
        let candidates: [String]
        if let session = sessions.current {
            candidates = [session.gameId]
        } else {
            let games = (try? store.games()) ?? []
            candidates = games
                .sorted { ($0.lastPlayed ?? .distantPast) > ($1.lastPlayed ?? .distantPast) }
                .prefix(10)
                .map(\.id)
        }
        for gameId in candidates {
            if let found = walkthroughs.currentStep(gameId: gameId) {
                return (gameId, found.chapter, found.step)
            }
        }
        return nil
    }

    /// A step as Siri says it: the chapter, then the step (a spoiler one says so instead).
    private static func line(_ chapter: Walkthrough.Chapter, _ step: ChapterSteps.Step) -> String {
        let text = step.spoiler && !DisplaySettings.showsSpoilers ? String(localized: "intent.step.spoiler") : WalkthroughText.plain(step.text)
        return String(localized: "intent.step.line \(chapter.title) \(text)")
    }

    // MARK: Widgets

    /// What the widgets and the Control Center's button show: the snapshot of the library, the
    /// walkthrough's step to do now and the game the button opens.
    func writeWidgets() {
        var step: WidgetSnapshot.Step?
        if let found = stepToDo(), let game = try? store.game(found.gameId) {
            let number = (assistant.walkthroughs.walkthrough(for: found.gameId)?.chapters
                .firstIndex { $0.id == found.chapter.id } ?? 0) + 1
            step = WidgetSnapshot.Step(
                gameId: found.gameId,
                gameName: game.name,
                chapterId: found.chapter.id,
                stepId: found.step.id,
                chapterText: String(localized: "walkthrough.activity.chapter \(number) \(found.chapter.title)"),
                text: Self.stepText(found.step)
            )
        }
        var session: WidgetSnapshot.SessionGame?
        if let running = sessions.current {
            session = .init(gameId: running.gameId, gameName: running.gameName, isRunning: true)
        } else if let gameId = nextSessionGameId(), let game = try? store.game(gameId) {
            session = .init(gameId: gameId, gameName: game.name, isRunning: false)
        }
        WidgetSnapshotWriter.write(store: store, step: step, session: session)
    }

    /// The game whose next step opens from outside the app: the running session's, the walkthrough's,
    /// then the one the person goes for, then the one played last.
    func nextSessionGameId() -> String? {
        if let running = sessions.current { return running.gameId }
        if let found = stepToDo() { return found.gameId }
        let games = (try? store.games()) ?? []
        let plans = (try? store.plans()) ?? [:]
        if let chasing = games
            .filter({ plans[$0.id] == .chasing && !$0.isCompleted })
            .max(by: { $0.progress < $1.progress }) {
            return chasing.id
        }
        return games
            .filter { !$0.isCompleted && $0.lastPlayed != nil }
            .max { ($0.lastPlayed ?? .distantPast) < ($1.lastPlayed ?? .distantPast) }?
            .id
    }

    /// A step as the lock screen and the Live Activity show it (a spoiler one says so instead).
    private static func stepText(_ step: ChapterSteps.Step) -> String {
        // No "Show" button there, so the words do not name one.
        step.spoiler && !DisplaySettings.showsSpoilers ? String(localized: "walkthrough.step.spoiler.short") : WalkthroughText.plain(step.text)
    }

    // MARK: Sessions

    /// The app opened or came back: first what runs on the console, so that time PSN has just added to
    /// the running game starts its session and does not go into the journal as a finished one, then
    /// the library.
    func opened() async {
        await watchConsole()
        await sync.sync()
        refreshSinceLastTime()
    }

    @ObservationIgnored private var watching: Task<Void, Never>?

    /// A look at the console (PSN is asked at most every three minutes, or now with `force`): the
    /// session of the game that runs starts by itself, and ends once the game is closed.
    func watchConsole(force: Bool = false) async {
        if let watching { return await watching.value }
        guard isActive, phase == .signedIn, !ScreenshotDemo.isOn else { return }
        let task = Task { await look(force: force) }
        watching = task
        await task.value
        watching = nil
    }

    private func look(force: Bool) async {
        let console = await sync.console(force: force)
        guard phase == .signedIn else { return }
        runningGameId = console.state.gameId
        if console.isFresh { await sessions.observe(console.state) }
    }

    /// When the person last had the journal's news on the screen: later sessions are "since last time".
    private static let journalSeenKey = "journal.seenAt"
    /// Older than this it is no news.
    private static let journalNewsDays = 7.0

    private func refreshSinceLastTime() {
        guard !ScreenshotDemo.isOn else { return }
        let defaults = UserDefaults.standard
        guard let seenAt = defaults.object(forKey: Self.journalSeenKey) as? Date else {
            // The first launch: what is in the journal already is not new.
            defaults.set(Date(), forKey: Self.journalSeenKey)
            return
        }
        let since = max(seenAt, Date().addingTimeInterval(-Self.journalNewsDays * 86_400))
        let found = ((try? store.sessions(limit: 60)) ?? []).filter { ($0.endedAt ?? .distantPast) > since }
        guard let latest = found.max(by: { ($0.endedAt ?? .distantPast) < ($1.endedAt ?? .distantPast) }) else {
            sinceLastTime = nil
            return
        }
        let same = found.filter { $0.gameId == latest.gameId }
        let seconds = same.reduce(0) { $0 + $1.playedSeconds }
        let earned = Set(same.flatMap(\.earnedTrophyIds))
        guard seconds >= PlayJournal.minimum || !earned.isEmpty else {
            sinceLastTime = nil
            return
        }
        let names = ((try? store.game(latest.gameId))?.trophies ?? [])
            .filter { earned.contains($0.trophyId) }
            .sorted { ($0.earnedAt ?? .distantPast) < ($1.earnedAt ?? .distantPast) }
            .map(\.name)
        let news = SinceLastTime(sessionId: latest.sessionId, gameId: latest.gameId, seconds: seconds, trophyNames: names)
        if news != sinceLastTime { sinceLastTime = news }
    }

    /// The person has seen it.
    func dismissSinceLastTime() {
        UserDefaults.standard.set(Date(), forKey: Self.journalSeenKey)
        sinceLastTime = nil
    }

    /// The summary of the session played last, where "where I stopped" is written.
    func openSinceLastTimeNote() {
        guard let news = sinceLastTime else { return }
        endedSession = try? store.session(news.sessionId)
    }

    /// The server's client: App Attest on a device, the dev token in the Simulator; nil without
    /// a server (docs/assistant.md §7). Every request carries the Pro transaction, if any.
    private static func assistantTransport(subscription: ProStore.Subscription) -> (any AssistantTransport)? {
        if ScreenshotDemo.isOn { return AssistantDemoTransport() }
        guard let url = AssistantConfig.serverURL else { return nil }
        let signer: (any AssistantSigner)?
        if AssistantAttestation.isSupported {
            signer = AssistantAttestation(baseURL: url)
        } else if let token = AssistantConfig.devToken {
            signer = DevTokenSigner(token: token)
        } else {
            signer = nil
        }
        return AssistantServerClient(
            baseURL: url,
            signer: signer.map { ProSigner(base: $0) { subscription.get() } }
        )
    }

    /// Trophy notifications' client: the server and a signature, as Plati's (nil: unavailable).
    private static func alertsClient() -> TrophyAlertsClient? {
        guard !ScreenshotDemo.isOn, let url = AssistantConfig.serverURL else { return nil }
        if AssistantAttestation.isSupported {
            return TrophyAlertsClient(baseURL: url, signer: AssistantAttestation(baseURL: url))
        }
        if let token = AssistantConfig.devToken {
            return TrophyAlertsClient(baseURL: url, signer: DevTokenSigner(token: token))
        }
        return nil
    }

    func endSession() async {
        isShowingSession = false
        await sessions.end()
    }

    /// iOS woke the app in the background: sync, and tell about new trophies.
    func backgroundRefresh() async {
        isActive = false
        BackgroundRefresh.schedule()
        guard await client.isSignedIn else { return }
        await sync.sync(force: true)
    }

    func celebrationShown() {
        celebration = nil
    }

    private func celebrate(_ trophies: [TrophyRecord]) {
        guard !trophies.isEmpty else { return }
        celebration = Celebration(
            trophyNames: trophies.map(\.name),
            isPlatinum: trophies.contains { $0.type == .platinum }
        )
        if let platinum = trophies.first(where: { $0.type == .platinum }) {
            celebratePlatinum(gameId: platinum.gameId)
        }
    }

    /// The platinum's moment over the whole app.
    func celebratePlatinum(gameId: String) {
        guard let game = try? store.game(gameId) else { return }
        let platinums = (try? store.games())?.filter(\.isPlatinumEarned).count ?? 0
        platinumMoment = PlatinumMoment(gameId: gameId, gameName: game.name, count: max(1, platinums))
    }

    func platinumMomentShown() {
        platinumMoment = nil
    }

    private func updateLiveActivity(_ session: PlaySessionRecord?) {
        guard let session else {
            liveActivity.end()
            return
        }
        let game = try? store.game(session.gameId)
        let lastTrophy = sessions.lastEarned.last
        var step: SessionActivityAttributes.ContentState.Step?
        let walkthroughs = assistant.walkthroughs
        if let found = walkthroughs.currentStep(gameId: session.gameId),
           let plan = walkthroughs.walkthrough(for: session.gameId) {
            let number = (plan.chapters.firstIndex { $0.id == found.chapter.id } ?? 0) + 1
            step = .init(
                chapterId: found.chapter.id,
                stepId: found.step.id,
                chapterText: String(localized: "walkthrough.activity.chapter \(number) \(found.chapter.title)"),
                text: Self.stepText(found.step),
                doneLabel: String(localized: "walkthrough.activity.done")
            )
        }
        liveActivity.update(session: session, game: game, goals: sessions.goalTrophies(), lastTrophy: lastTrophy, step: step)
    }

    func start() async {
        if ScreenshotDemo.isOn {
            // The made-up library first, then the person's side; the screens open on all of it.
            await sync.sync(force: true)
            await ScreenshotDemo.prepare(self)
            phase = .signedIn
            runningGameId = sessions.current?.gameId
            isShowingSession = ScreenshotDemo.screen == .session
            return
        }
        alerts.configure(client: Self.alertsClient())
        pro.start()
        phase = await client.isSignedIn ? .signedIn : .signedOut
    }

    func signIn(npsso: String, method: ProductEvent.SignInMethod = .sony) async throws {
        do {
            try await client.signIn(npsso: npsso)
        } catch {
            ProductAnalytics.shared.error(.signIn, error)
            throw error
        }
        didSignIn()
        ProductAnalytics.shared.capture(.signedIn(method))
        // Notifications that were on (or paused when Sony refused the server's grant) get a new
        // grant from the same sign-in.
        let client = client
        Task { await alerts.signedIn(npsso: npsso, psn: client) }
    }

    /// Signs out of PSN and forgets what PSN gave. The person's own plans stay on the device.
    func signOut() async {
        await sessions.end()
        await alerts.turnOff()
        try? await client.signOut()
        try? store.eraseCache()
        // An outfit this account's trophies opened.
        UserDefaults.standard.removeObject(forKey: PlatiCreature.choiceKey)
        AIConsent.forget()
        SpotlightIndex.eraseAll()
        sync.reset()
        friends.reset()
        runningGameId = nil
        sinceLastTime = nil
        stepsGameId = nil
        endedSession = nil
        phase = .signedOut
    }

    /// Errors of loading: an expired session ends in the sign-in screen, everything else stays
    /// with the screen that loads.
    func handle(_ error: any Error) {
        if let error = error as? PSNError, error == .sessionExpired || error == .notSignedIn {
            ProductAnalytics.shared.error(.sessionExpired, error)
            signOutReason = error.userMessage
            phase = .signedOut
        }
    }

    private func didSignIn() {
        signOutReason = nil
        phase = .signedIn
    }
}

/// The language PSN answers in: the app's own (Russian or English).
enum AppLanguage {
    /// "ru" or "en": the language Plati answers in.
    static var code: String {
        (Bundle.main.preferredLocalizations.first ?? "ru").hasPrefix("en") ? "en" : "ru"
    }

    static var psnLanguage: String {
        code == "en" ? "en-US" : "ru-RU"
    }
}
