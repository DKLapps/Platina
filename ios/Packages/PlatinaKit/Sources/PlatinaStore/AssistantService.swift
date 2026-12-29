#if canImport(SwiftData)
import Foundation
import Observation
import SwiftData
import PlatinaAssistant

/// A message as the chat shows it.
public struct ChatMessage: Codable, Equatable, Identifiable, Sendable {
    public enum Role: String, Codable, Sendable {
        case user, assistant
        /// Something that happened, not said: "the session started", shown as a divider.
        case event
    }

    public let id: String
    public let role: Role
    public var text: String
    public let date: Date
    public var failed: Bool
    /// What Plati showed under the text: checklists, steps, trophies, warnings, quick replies.
    public var cards: [ChatCard]
    /// The photo the person sent with it, small (a JPEG thumbnail).
    public var photo: Data?

    public init(
        id: String = UUID().uuidString, role: Role, text: String, date: Date, failed: Bool = false,
        cards: [ChatCard] = [], photo: Data? = nil
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.date = date
        self.failed = failed
        self.cards = cards
        self.photo = photo
    }

    enum CodingKeys: String, CodingKey {
        case id, role, text, date, failed, cards, photo
    }

    /// Lenient: a message kept before cards existed has none.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        role = try container.decode(Role.self, forKey: .role)
        text = try container.decode(String.self, forKey: .text)
        date = try container.decode(Date.self, forKey: .date)
        failed = try container.decodeIfPresent(Bool.self, forKey: .failed) ?? false
        cards = (try? container.decodeIfPresent([ChatCard].self, forKey: .cards)) ?? []
        photo = try container.decodeIfPresent(Data.self, forKey: .photo)
    }

    /// The quick replies under the message, if Plati suggested any.
    public var replies: [String] {
        cards.flatMap { card -> [String] in
            if case .replies(let replies) = card { return replies }
            return []
        }
    }
}

/// A card Plati shows in the chat (a display tool, docs/assistant.md §5). It names what to show;
/// the chat draws it from the app's data, so a checklist's ticks are the walkthrough's.
public enum ChatCard: Codable, Equatable, Sendable {
    case checklist(gameId: String, chapterId: String, stepIds: [String])
    case step(gameId: String, chapterId: String, stepId: String)
    case trophies(gameId: String, trophyIds: [Int])
    /// `missable`, `choice`, `point_of_no_return`, `glitch`, `online`, `other`.
    case warning(kind: String, title: String?, text: String)
    case replies([String])
}

/// The thread's tools: display tools become the turn's cards, the rest go to Plati's toolkit.
@MainActor
final class ThreadToolkit: AssistantToolExecuting {
    private let base: AssistantToolkit
    /// The cards of the turn in progress.
    var cards: [ChatCard] = []

    init(base: AssistantToolkit) {
        self.base = base
    }

    func execute(name: String, input: JSONValue) async -> AssistantToolOutput {
        guard let tool = AssistantProtocol.Tool(rawValue: name), tool.isDisplay else {
            return await base.execute(name: name, input: input)
        }
        let result = base.displayCard(tool, input: input)
        guard let card = result.card else { return .failure(result.error ?? "Not shown.") }
        if case .replies = card {
            // One row of quick replies per reply: the last one stands.
            cards.removeAll { if case .replies = $0 { return true } else { return false } }
        }
        cards.append(card)
        return .success(["shown": true])
    }
}

/// How a message of the person's goes, for the anonymous statistics (docs/domains/analytics.md):
/// never its text.
public enum ChatTurn: Equatable, Sendable {
    case asked(hasPhoto: Bool)
    case answered
    /// The failure's code, `pro` for the free limit.
    case failed(String)
}

/// One conversation with Plati: the general one or a game's (docs/assistant.md §6). Kept in the
/// person's store after every turn.
@MainActor
@Observable
public final class ChatThread {
    public let gameId: String
    public private(set) var messages: [ChatMessage]
    public private(set) var isResponding = false
    /// The tool or search running now, for the "thinking" line.
    public private(set) var step: String?
    /// The reply as it streams.
    public private(set) var streamingText = ""
    /// The last turn's failure, for its Retry: the server's code. "pro" is the free limit: its
    /// message is not marked as failed. "consent": sending data to Anthropic is not allowed
    /// (`AIConsent`), the same.
    public private(set) var failure: String?

    private let conversation: AssistantConversation?
    private let threadToolkit: ThreadToolkit
    private let record: ConversationRecord
    private let store: LibraryStore
    private let context: () -> String
    private let onQuota: (AssistantQuota) -> Void
    private let consent: AIConsent
    @ObservationIgnored private var lastContext: String?
    @ObservationIgnored private var lastQuestion: (text: String, role: ChatMessage.Role, image: AssistantImage?)?
    private let now: () -> Date

    init(
        gameId: String,
        record: ConversationRecord,
        store: LibraryStore,
        transport: (any AssistantTransport)?,
        toolkit: AssistantToolkit,
        language: String,
        consent: AIConsent,
        context: @escaping () -> String,
        onQuota: @escaping (AssistantQuota) -> Void,
        now: @escaping () -> Date
    ) {
        self.gameId = gameId
        self.consent = consent
        self.onQuota = onQuota
        self.record = record
        self.store = store
        self.context = context
        self.now = now
        messages = (try? JSONDecoder().decode([ChatMessage].self, from: record.displayData)) ?? []
        let wire = (try? JSONDecoder().decode([AssistantWireMessage].self, from: record.messagesData)) ?? []
        let threadToolkit = ThreadToolkit(base: toolkit)
        self.threadToolkit = threadToolkit
        conversation = transport.map {
            AssistantConversation(transport: $0, toolkit: threadToolkit, language: language, messages: wire)
        }
    }

    public var isAvailable: Bool { conversation != nil }

    /// Sends a message and waits for Plati's answer. Without the person's permission (`AIConsent`)
    /// it goes nowhere, not into the chat either.
    /// - Parameter role: `.event` for what the app says on the person's behalf ("the session
    ///   started"): the chat shows it as a divider, the model reads it as a message.
    /// - Parameter photo: a photo of the screen ("where am I?"): the image Plati sees and the
    ///   thumbnail the chat keeps.
    public func send(_ text: String, as role: ChatMessage.Role = .user, photo: (image: AssistantImage, thumbnail: Data)? = nil) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isResponding else { return }
        guard consent.isGiven else {
            failure = WalkthroughService.noConsent
            return
        }
        messages.append(ChatMessage(role: role, text: trimmed, date: now(), photo: photo?.thumbnail))
        if role == .user { onTurn?(.asked(hasPhoto: photo != nil)) }
        await respond(to: trimmed, role: role, image: photo?.image)
    }

    /// Sends the failed question again.
    public func retry() async {
        guard let lastQuestion, failure != nil, !isResponding else { return }
        if let index = messages.lastIndex(where: { $0.role == lastQuestion.role && $0.text == lastQuestion.text }) {
            messages[index].failed = false
        }
        await respond(to: lastQuestion.text, role: lastQuestion.role, image: lastQuestion.image)
    }

    /// Starts the thread over.
    public func clear() {
        guard !isResponding else { return }
        messages = []
        failure = nil
        lastContext = nil
        record.messagesData = Data()
        record.displayData = Data()
        record.updatedAt = now()
        try? store.context.save()
        conversationReset?()
    }

    @ObservationIgnored var conversationReset: (() -> Void)?
    /// The person's own messages (not the app's `.event` ones) and how each ended.
    @ObservationIgnored var onTurn: ((ChatTurn) -> Void)?

    private func respond(to text: String, role: ChatMessage.Role, image: AssistantImage? = nil) async {
        await answer(text, role: role, image: image)
        if role == .user { onTurn?(failure.map { .failed($0) } ?? .answered) }
    }

    private func answer(_ text: String, role: ChatMessage.Role, image: AssistantImage?) async {
        guard let conversation else {
            failure = "not_configured"
            markFailed(text)
            return
        }
        isResponding = true
        failure = nil
        streamingText = ""
        step = nil
        lastQuestion = (text, role, image)
        defer {
            isResponding = false
            step = nil
            streamingText = ""
        }
        if await conversation.trimIfNeededInBackground() { lastContext = nil }
        threadToolkit.cards = []
        let current = context()
        let contextBlock = current == lastContext ? nil : current
        do {
            let reply = try await conversation.send(text, image: image, context: contextBlock) { [weak self] progress in
                guard let self else { return }
                switch progress {
                case .tool(let name): step = name
                case .search: step = "web_search"
                case .text(let text): streamingText = text
                case .quota(let quota): onQuota(quota)
                }
            }
            lastContext = current
            messages.append(ChatMessage(role: .assistant, text: reply.text, date: now(), cards: threadToolkit.cards))
            threadToolkit.cards = []
            lastQuestion = nil
        } catch let error as AssistantConversationError {
            switch error {
            case .stream(let code, _): failure = code
            case .noReply: failure = "no_reply"
            case .tooManySteps: failure = "too_many_steps"
            }
            markFailed(text)
        } catch let error as AssistantServerError {
            failure = Self.code(error)
            markFailed(text)
        } catch {
            failure = "offline"
            markFailed(text)
        }
        await persist(conversation)
    }

    private func markFailed(_ text: String) {
        // The free limit and a permission taken back half way are not the message's failure: the
        // chat says them in a card of their own.
        guard failure != "pro", failure != WalkthroughService.noConsent else { return }
        if let index = messages.lastIndex(where: { $0.text == text }) {
            messages[index].failed = true
        }
    }

    /// Keeps the thread after a turn. The JSON is made off the main thread: a long thread with
    /// photos of the screen in it is a few megabytes, and encoding it held the chat's scroll.
    /// The thread stays responding until it is kept, so nothing changes it meanwhile.
    private func persist(_ conversation: AssistantConversation) async {
        let wire = conversation.messages
        let shown = messages
        let encoded = await Task.detached(priority: .utility) {
            (wire: (try? JSONEncoder().encode(wire)) ?? Data(), shown: (try? JSONEncoder().encode(shown)) ?? Data())
        }.value
        record.messagesData = encoded.wire
        record.displayData = encoded.shown
        record.updatedAt = now()
        try? store.context.save()
    }

    private static func code(_ error: AssistantServerError) -> String {
        switch error {
        case .notConfigured: "not_configured"
        case .invalidRequest: "invalid"
        case .quotaExceeded: "quota"
        case .proRequired: "pro"
        case .regionUnavailable: "region_unavailable"
        case .disabled: "disabled"
        case .consentRequired: WalkthroughService.noConsent
        case .attestation: "attest"
        case .http: "server"
        }
    }
}

/// Plati (docs/assistant.md): its conversations, its tools, and its part in sessions: a plan at
/// the start, a summary at the end.
@MainActor
@Observable
public final class AssistantService {
    public let isConfigured: Bool
    public let guides: GuideService
    public let walkthroughs: WalkthroughService
    /// The month's count from the server's last answer, kept for the next launch.
    public private(set) var quota: MonthlyQuota?

    /// Called for the person's messages to Plati and how each ended; `isGame`: a game's own
    /// conversation, not the general one.
    @ObservationIgnored public var onTurn: ((_ isGame: Bool, ChatTurn) -> Void)?

    private static let quotaKey = "plati.quota"
    @ObservationIgnored private var threads: [String: ChatThread] = [:]
    private let store: LibraryStore
    private let sessions: SessionTracker
    private let transport: (any AssistantTransport)?
    private let toolkit: AssistantToolkit
    private let language: String
    private let consent: AIConsent
    private let now: () -> Date

    /// - Parameter consent: the person's permission to send data to Anthropic. Everything that
    ///   reaches the model from here asks it: the conversations, guides, walkthroughs, chapters.
    public init(
        store: LibraryStore,
        sessions: SessionTracker,
        transport: (any AssistantTransport)?,
        language: String,
        consent: AIConsent,
        gameHelp: GameHelpService? = nil,
        walkthroughTransport: (any WalkthroughTransport)? = nil,
        now: @escaping () -> Date = { Date() }
    ) {
        let builds = (walkthroughTransport ?? (transport as? any WalkthroughTransport))?.askingForBuilds(consent)
        let transport = transport?.asking(consent)
        self.store = store
        self.sessions = sessions
        self.transport = transport
        self.language = language
        self.consent = consent
        self.now = now
        isConfigured = transport != nil
        let guides = GuideService(store: store, transport: transport, language: language, consent: consent, now: now)
        self.guides = guides
        let walkthroughs = WalkthroughService(
            store: store, transport: builds, language: language, consent: consent, now: now
        )
        self.walkthroughs = walkthroughs
        toolkit = AssistantToolkit(
            store: store, sessions: sessions, guides: guides, gameHelp: gameHelp, walkthroughs: walkthroughs, now: now
        )
        quota = UserDefaults.standard.data(forKey: Self.quotaKey)
            .flatMap { try? JSONDecoder().decode(MonthlyQuota.self, from: $0) }
    }

    /// The conversation about a game (nil: the general one).
    public func thread(gameId: String?) -> ChatThread {
        let key = gameId ?? ""
        if let thread = threads[key] { return thread }
        let record: ConversationRecord
        let descriptor = FetchDescriptor<ConversationRecord>(predicate: #Predicate { $0.gameId == key })
        if let existing = try? store.context.fetch(descriptor).first {
            record = existing
        } else {
            record = ConversationRecord(gameId: key, updatedAt: now())
            store.context.insert(record)
            try? store.context.save()
        }
        let thread = ChatThread(
            gameId: key, record: record, store: store, transport: transport, toolkit: toolkit,
            language: language, consent: consent, context: { [weak self] in self?.appContext(gameId: gameId) ?? "" },
            onQuota: { [weak self] in self?.keep($0) }, now: now
        )
        thread.conversationReset = { [weak self] in
            self?.threads[key] = nil
        }
        thread.onTurn = { [weak self] turn in
            self?.onTurn?(gameId != nil, turn)
        }
        threads[key] = thread
        return thread
    }

    private func keep(_ new: AssistantQuota) {
        let monthly = MonthlyQuota(new, at: now())
        guard monthly != quota else { return }
        quota = monthly
        UserDefaults.standard.set(try? JSONEncoder().encode(monthly), forKey: Self.quotaKey)
    }

    /// Asked for on the session's screen: Plati looks at the guide and the trophies and sets 2–4 goals.
    public func planSession(_ session: PlaySessionRecord) async {
        guard isConfigured else { return }
        let text = language == "en"
            ? "I'm starting a session in \(session.gameName). Plan it: set 2–4 goals for today and warn me about missables."
            : "Начинаю сессию в \(session.gameName). Спланируй её: поставь 2–4 цели на сегодня и предупреди о пропускаемых."
        await thread(gameId: session.gameId).send(text, as: .event)
    }

    /// A finished session, asked for on its summary: Plati writes its summary and what to do next into the journal.
    public func summarizeSession(_ session: PlaySessionRecord) async {
        guard isConfigured else { return }
        let minutes = Int(session.playedSeconds / 60)
        let text = language == "en"
            ? "The session is over: \(minutes) min, \(session.earnedTrophyIds.count) trophies. Write its summary and next steps (save_session_summary, session \(session.sessionId))."
            : "Сессия закончена: \(minutes) мин, трофеев: \(session.earnedTrophyIds.count). Подведи итог и что дальше (save_session_summary, сессия \(session.sessionId))."
        await thread(gameId: session.gameId).send(text, as: .event)
    }

    /// The `<app_context>` block (docs/assistant.md §3).
    func appContext(gameId: String?) -> String {
        var lines: [String] = []
        let today = now()
        lines.append("date: \(today.formatted(.iso8601.year().month().day())) (\(today.formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "en_US")))))")
        lines.append("language: \(language)")
        // The person's choice in Settings: Plati may name what the app already shows.
        if DisplaySettings.showsHiddenTrophies { lines.append("hidden_trophies: shown") }
        if DisplaySettings.showsSpoilers { lines.append("spoilers: shown") }
        if let profile = try? store.profile() {
            lines.append("psn: \(profile.onlineId ?? "?"), trophy level \(profile.level)")
        }
        if let gameId, let game = try? store.game(gameId) {
            let status = (try? store.plans()[gameId]) ?? .none
            lines.append("open_game: \(game.id) «\(game.name)», \(game.progress)%, status \(status.rawValue)")
        }
        if let session = sessions.current {
            let minutes = Int(session.elapsed(at: today) / 60)
            let done = session.goalTrophyIds.filter { session.isGoalDone($0) }.count
            lines.append("session: running in \(session.gameId) «\(session.gameName)», id \(session.sessionId), \(minutes) min, goals \(done)/\(session.goalTrophyIds.count), trophies \(session.earnedTrophyIds.count)")
        }
        return "<app_context>\n" + lines.joined(separator: "\n") + "\n</app_context>"
    }
}
#endif
