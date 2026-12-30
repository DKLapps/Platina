import SwiftUI
import PhotosUI
import ImageIO
import DesignTokens
import DesignSupport
import DesignComponents
import PlatinaCore
import PlatinaStore
import PlatinaAssistant

/// A conversation with Plati (docs/domains/screens.md §3.6): the messages, the "thinking" line while a tool
/// runs, the reply as it streams, suggestions on an empty chat, the field.
struct ChatView: View {
    let thread: ChatThread
    var suggestions: [String] = []

    @Environment(AppModel.self) private var app
    @State private var draft = ""
    @State private var photoItem: PhotosPickerItem?
    /// The photo picked, on the field until the person sends it.
    @State private var photo: (image: AssistantImage, thumbnail: Data)?
    @State private var isShowingPro = false
    /// The person's permission to send data to Anthropic, a switch in Settings.
    @AppStorage(AIConsent.key) private var sendsData = false
    @State private var isShowingSettings = ScreenshotDemo.screen == .aisettings
    @FocusState private var isFocused: Bool

    /// Plati answers here: the thread has its server, and the device signs requests.
    private var canTalk: Bool { thread.isAvailable && PlatiAvailability.current.canWrite }

    /// The person can ask: Plati is here, and they allowed what it sends.
    private var canAsk: Bool { canTalk && sendsData }

    /// The month's free questions ran out on the last message.
    private var isLimitReached: Bool { sendsData && thread.failure == "pro" && !thread.isResponding }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: AppSpacing.md) {
                    if thread.messages.isEmpty, !thread.isResponding {
                        intro
                    }
                    ForEach(thread.messages) { message in
                        row(message)
                            .id(message.id)
                    }
                    if thread.isResponding {
                        // Its own view: the reply streams in many pieces a second, and only this
                        // part reads it, not every message above.
                        RespondingView(thread: thread, proxy: proxy)
                            .id("responding")
                    }
                    if isLimitReached {
                        FreeLimitCard { isShowingPro = true }
                            .id("limit")
                            .transition(.messageBubble(.incoming))
                    }
                    if canTalk, !sendsData, !thread.messages.isEmpty, !thread.isResponding {
                        PlatiConsentCard { isShowingSettings = true }
                            .id("consent")
                    }
                }
                .screenPadding()
                .readableWidth()
                .padding(.vertical, AppSpacing.lg)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            .onChange(of: thread.messages.count) { scrollToEnd(proxy) }
            .onChange(of: isLimitReached) { _, reached in
                guard reached else { return }
                scrollToEnd(proxy)
                AccessibilityAnnouncer.announce(String(localized: "plati.limit.title"))
            }
            .onAppear { scrollToEnd(proxy, animated: false) }
        }
        .proSheet(isPresented: $isShowingPro, from: .plati)
        .aiSettings(isPresented: $isShowingSettings)
        // Allowed after it was taken back in the middle of an answer: the question goes again.
        .onChange(of: sendsData) { _, isAllowed in
            if isAllowed, thread.failure == WalkthroughService.noConsent { Task { await thread.retry() } }
        }
        // Bought from the limit's card: the question it stopped goes again.
        .onChange(of: app.pro.isPro) { _, isPro in
            if isPro, isLimitReached { Task { await thread.retry() } }
        }
        .safeAreaBar(edge: .bottom) {
            VStack(spacing: AppSpacing.sm) {
                if let questionsLeft {
                    Text(verbatim: questionsLeft)
                        .font(AppTypography.caption)
                        .foregroundStyle(AppColors.Text.secondary)
                        .multilineTextAlignment(.center)
                }
                if let photo {
                    AttachedPhoto(thumbnail: photo.thumbnail) {
                        withAnimation(AppAnimation.gentleSpring) { self.photo = nil }
                    }
                    .transition(.popIn)
                }
                MessageComposer(
                    text: $draft,
                    placeholder: placeholder,
                    isSending: thread.isResponding,
                    // A photo goes without words too: Plati is asked where it is.
                    canSend: photo == nil ? nil : true,
                    focus: $isFocused,
                    leading: {
                        // "Where am I?": a photo of the TV or a PS5 screenshot.
                        PhotosPicker(selection: $photoItem, matching: .images) {
                            MessageComposerAccessory(systemImage: "photo")
                        }
                        .accessibilityLabel(Text("plati.photo.attach"))
                    },
                    onSend: send
                )
                .disabled(!canAsk)
            }
            .screenPadding()
            .readableWidth()
            .padding(.bottom, AppSpacing.sm)
        }
        .background(AppColors.Background.page)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            photoItem = nil
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self) else { return }
                // A 12–48 MP photo, made small away from the main thread.
                let made = await Task.detached(priority: .userInitiated) { ChatPhoto.prepare(data) }.value
                guard let prepared = made else { return }
                withAnimation(AppAnimation.gentleSpring) { photo = prepared }
                AccessibilityAnnouncer.announce(String(localized: "plati.photo.attached"))
            }
        }
    }

    private var placeholder: String {
        if !canTalk { return String(localized: "plati.offline.placeholder") }
        return photo == nil ? String(localized: "plati.placeholder") : String(localized: "plati.photo.whereAmI")
    }

    private func send() {
        let typed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let attached = photo
        draft = ""
        photo = nil
        let text = typed.isEmpty && attached != nil ? String(localized: "plati.photo.whereAmI") : typed
        Task { await thread.send(text, photo: attached) }
    }

    // MARK: Rows

    @ViewBuilder
    private func row(_ message: ChatMessage) -> some View {
        switch message.role {
        case .user:
            VStack(alignment: .trailing, spacing: AppSpacing.xs) {
                if let data = message.photo, let image = SentPhotos.image(id: message.id, data: data) {
                    PhotoTile(image: image)
                        .accessibilityLabel(Text("plati.photo.sent"))
                }
                MessageBubble(
                    message.text,
                    role: .outgoing,
                    time: ScreenshotDemo.chatTime(message.date),
                    failure: message.failed ? failureText : nil,
                    onRetry: message.failed ? { retry() } : nil
                )
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .transition(.messageBubble(.outgoing))
        case .event:
            VStack(spacing: AppSpacing.xs) {
                ConversationDivider(eventTitle(message.text), systemImage: "gamecontroller")
                if message.failed {
                    InlineRetry(text: failureText) { retry() }
                }
            }
        case .assistant:
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                if !message.text.isEmpty {
                    MessageBubble(markdown: message.text, role: .incoming, time: ScreenshotDemo.chatTime(message.date))
                }
                ForEach(Array(message.cards.enumerated()), id: \.offset) { _, card in
                    ChatCardView(card: card)
                }
                // Quick replies under the last reply only, while nothing else is going on.
                if canAsk, message.id == thread.messages.last?.id, !thread.isResponding, !message.replies.isEmpty {
                    SuggestionChips(message.replies, systemImage: "arrowshape.turn.up.left") { reply in
                        Task { await thread.send(reply) }
                    }
                }
            }
            .transition(.messageBubble(.incoming))
        }
    }

    private var intro: some View {
        VStack(spacing: AppSpacing.lg) {
            PlatiCreature(mood: .happy, style: .hero, isInteractive: true)
                .frame(width: 180, height: 180)
                // Still while the person types: the keyboard's own animation and the field come
                // first.
                .designKitMotion(!isFocused)
                .accessibilityHidden(true)
            Text("plati.intro")
                .font(AppTypography.body)
                .foregroundStyle(AppColors.Text.secondary)
                .multilineTextAlignment(.center)
            if canTalk, !sendsData {
                PlatiConsentCard { isShowingSettings = true }
            }
            if canAsk, !suggestions.isEmpty {
                SuggestionChips(suggestions, systemImage: "sparkles", layout: .wrap) { suggestion in
                    Task { await thread.send(suggestion) }
                }
            }
            if !canTalk {
                StatusBanner(PlatiAvailability.current.message, status: .neutral, systemImage: "wrench.and.screwdriver")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, AppSpacing.xl)
    }

    private func retry() {
        Task { await thread.retry() }
    }

    /// What is left of the month's free questions, once there are few. "At most": the server
    /// counts Plati's steps, and a question can take several.
    private var questionsLeft: String? {
        guard canAsk, !app.pro.isPro, !isLimitReached,
              let left = app.assistant.quota?.remaining(at: Date()), left <= 10 else { return nil }
        return left > 0
            ? String(localized: "plati.left \(left)")
            : String(localized: "plati.left.none \(FreeLimitCard.renewalDay)")
    }

    // MARK: Texts

    private var failureText: String {
        switch thread.failure {
        case "quota": String(localized: "plati.error.quota")
        case "region_unavailable": String(localized: "plati.error.region")
        case "disabled": String(localized: "plati.error.disabled")
        case "not_configured": PlatiAvailability.current.message
        case "attest": PlatiAvailability.current == .unsupportedDevice ? PlatiAvailability.current.message : String(localized: "plati.error.attest")
        case "offline": String(localized: "plati.error.offline")
        default: String(localized: "plati.error.generic")
        }
    }

    /// The app's own messages read as events: the first line, without the instructions for Plati.
    private func eventTitle(_ text: String) -> String {
        if text.hasPrefix("Начинаю сессию") || text.hasPrefix("I'm starting a session") {
            return String(localized: "plati.event.sessionStarted")
        }
        if text.hasPrefix("Сессия закончена") || text.hasPrefix("The session is over") {
            return String(localized: "plati.event.sessionEnded")
        }
        return text
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy, animated: Bool = true) {
        let target: String? = thread.isResponding ? "responding" : isLimitReached ? "limit"
            : canTalk && !sendsData && !thread.messages.isEmpty ? "consent" : thread.messages.last?.id
        guard let target else { return }
        if animated {
            withAnimation(AppAnimation.gentleSpring) { proxy.scrollTo(target, anchor: .bottom) }
        } else {
            proxy.scrollTo(target, anchor: .bottom)
        }
    }
}

/// The reply while Plati works on it: the creature and the step, then the text as it streams.
/// It alone reads the stream, so a piece of the reply redraws this, not the conversation.
private struct RespondingView: View {
    let thread: ChatThread
    let proxy: ScrollViewProxy
    /// When the chat last followed the reply down: at most a few times a second, without an
    /// animation, where a spring per piece retargeted the last one and the scroll shook.
    @State private var lastFollowed = Date.distantPast

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            if thread.streamingText.isEmpty {
                HStack(spacing: AppSpacing.sm) {
                    PlatiCreature(mood: thread.step == nil ? .thinking : .working(progress: 0.5), style: .compact)
                        .frame(width: 32, height: 32)
                        .accessibilityHidden(true)
                    Text(stepText)
                        .font(AppTypography.caption)
                        .thinkingShimmer()
                }
                TypingIndicator()
                    .transition(.popIn)
            } else {
                MessageBubble(markdown: thread.streamingText, role: .incoming)
            }
        }
        .onChange(of: thread.streamingText) { _, _ in
            let now = Date()
            guard now.timeIntervalSince(lastFollowed) > 0.25 else { return }
            lastFollowed = now
            proxy.scrollTo("responding", anchor: .bottom)
        }
    }

    private var stepText: String {
        switch thread.step {
        case nil: String(localized: "plati.step.thinking")
        case "web_search": String(localized: "plati.step.search")
        case "get_guide": String(localized: "plati.step.guide")
        case "list_trophies": String(localized: "plati.step.trophies")
        case "get_game", "list_games": String(localized: "plati.step.games")
        case "get_sessions", "get_current_session": String(localized: "plati.step.sessions")
        case "set_session_goals": String(localized: "plati.step.goals")
        case "get_walkthrough", "get_chapter": String(localized: "plati.step.walkthrough")
        case "show_checklist", "show_step", "show_trophies", "show_warning", "suggest_replies": String(localized: "plati.step.cards")
        default: String(localized: "plati.step.working")
        }
    }
}

/// The photo that goes with the next message, over the field, and the way to take it off.
private struct AttachedPhoto: View {
    let thumbnail: Data
    let onRemove: () -> Void
    @State private var image: UIImage?

    var body: some View {
        PhotoTile(image: image)
            .overlay(alignment: .topTrailing) {
                Button {
                    HapticManager.light()
                    onRemove()
                } label: {
                    Icon("xmark.circle.fill", size: AppIconSize.lg)
                        .foregroundStyle(AppColors.Text.primary)
                        .background(.surfaceBackground, in: Circle())
                        .padding(AppSpacing.xs)
                        .tapTarget()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("plati.photo.remove"))
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("plati.photo.attached"))
            .frame(maxWidth: .infinity, alignment: .leading)
            .task(id: thumbnail) { image = UIImage(data: thumbnail) }
    }
}

/// The photos the person sent, decoded once: a message's row is built again whenever the chat
/// changes.
@MainActor
private enum SentPhotos {
    private static let cache = NSCache<NSString, UIImage>()

    static func image(id: String, data: Data) -> UIImage? {
        if let image = cache.object(forKey: id as NSString) { return image }
        guard let image = UIImage(data: data) else { return nil }
        cache.setObject(image, forKey: id as NSString)
        return image
    }
}

/// A photo for Plati: at most 1280 px on the long side as a JPEG (what Claude reads well, a few
/// hundred kilobytes), and a small thumbnail the chat keeps. ImageIO reads the photo straight at
/// those sizes, without decoding all of a 48 MP picture first; not on the main thread.
enum ChatPhoto {
    nonisolated static func prepare(_ data: Data) -> (image: AssistantImage, thumbnail: Data)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let full = jpeg(source, longSide: 1280),
              let thumbnail = jpeg(source, longSide: 360) else { return nil }
        return (AssistantImage(data: full, mediaType: "image/jpeg"), thumbnail)
    }

    private nonisolated static func jpeg(_ source: CGImageSource, longSide: Int) -> Data? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: longSide,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image).jpegData(compressionQuality: 0.6)
    }
}

/// The month's free questions ran out: what happened, when new ones come, and Platina Pro. Not a
/// failed message: trying again changes nothing until then.
private struct FreeLimitCard: View {
    let openPro: () -> Void

    /// "1 January", in the person's own time zone: the server's month starts by UTC.
    static var renewalDay: String {
        MonthlyQuota.renewal(after: Date()).formatted(.dateTime.day().month(.wide))
    }

    var body: some View {
        NoticeCard(
            title: String(localized: "plati.limit.title"),
            message: String(localized: "plati.limit.message \(Self.renewalDay) \(ProLimits.proQuestions.formatted())"),
            actionTitle: String(localized: "plati.limit.action"),
            action: openPro
        ) {
            PlatiCreature(mood: .happy, style: .compact)
                .frame(width: NoticeCardMetrics.leadingSize, height: NoticeCardMetrics.leadingSize)
                .accessibilityHidden(true)
        }
    }
}

/// A failed event's line with its Retry.
private struct InlineRetry: View {
    let text: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: AppSpacing.sm) {
            Text(verbatim: text)
                .font(AppTypography.caption)
                .foregroundStyle(AppColors.Status.negativeText)
            DSButton(String(localized: "common.retry"), appearance: .flat, size: .small, action: action)
        }
        .frame(maxWidth: .infinity)
    }
}

/// The Plati tab: the general conversation.
struct PlatiView: View {
    @Environment(AppModel.self) private var app
    @State private var isConfirmingClear = false
    @State private var isShowingWardrobe = false

    var body: some View {
        let thread = app.assistant.thread(gameId: nil)
        NavigationStack {
            ChatView(thread: thread, suggestions: [
                String(localized: "plati.suggestion.next"),
                String(localized: "plati.suggestion.fastest"),
                String(localized: "plati.suggestion.close"),
                String(localized: "plati.suggestion.missables"),
            ])
            .navigationTitle(Text("plati.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isShowingWardrobe = true
                    } label: {
                        Label(String(localized: "plati.wardrobe.title"), symbol: "hanger")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isConfirmingClear = true
                    } label: {
                        Label(String(localized: "plati.new"), symbol: "square.and.pencil")
                    }
                    .disabled(thread.messages.isEmpty || thread.isResponding)
                }
            }
            .confirmationDialog(Text("plati.new.confirm"), isPresented: $isConfirmingClear, titleVisibility: .visible) {
                Button(String(localized: "plati.new"), role: .destructive) { thread.clear() }
            }
            .navigationDestination(isPresented: $isShowingWardrobe) {
                PlatiWardrobeView()
            }
            .task {
                guard ScreenshotDemo.screen?.triesOn != nil else { return }
                // As a person would: from the chat, once it is on the screen.
                try? await Task.sleep(for: .seconds(2))
                isShowingWardrobe = true
            }
        }
    }
}

/// A game's conversation with Plati, from the game's screen: a sheet with Done on a phone, or a
/// panel beside the game on a wide screen (`.inspector`), which its screen's chat button opens and
/// closes.
struct GameChatSheet: View {
    let gameId: String
    let gameName: String
    /// Done in the bar: a sheet's way out; a panel has none.
    var showsDone = true
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ChatView(thread: app.assistant.thread(gameId: gameId), suggestions: [
                String(localized: "plati.game.suggestion.plan"),
                String(localized: "plati.game.suggestion.missables"),
                String(localized: "plati.game.suggestion.hardest"),
            ])
            .navigationTitle(Text(verbatim: gameName))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if showsDone {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(String(localized: "session.summary.done")) { dismiss() }
                    }
                }
            }
        }
    }
}

/// A game's chat with Plati over a screen: a panel beside it where the screen is wide (an iPad, a
/// Mac window), a sheet with Done on a phone.
///
/// A panel's bar buttons join the screen's own bar in the Games tab's split view, even while the
/// panel is closed: its Done stood on the game's screen. So the panel shows nothing on a phone,
/// and the chat there is a sheet of its own.
struct GameChatPresentation: ViewModifier {
    @Binding var isPresented: Bool
    let gameId: String
    let gameName: String
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var isWide: Bool { horizontalSizeClass == .regular }

    func body(content: Content) -> some View {
        content
            .inspector(isPresented: Binding(
                get: { isPresented && isWide },
                set: { isPresented = $0 }
            )) {
                if isWide {
                    GameChatSheet(gameId: gameId, gameName: gameName, showsDone: false)
                        .inspectorColumnWidth(min: AppLayout.cardMinWidth, ideal: AppLayout.sideColumnWidth)
                }
            }
            .sheet(isPresented: Binding(
                get: { isPresented && !isWide },
                set: { isPresented = $0 }
            )) {
                GameChatSheet(gameId: gameId, gameName: gameName)
            }
    }
}

extension View {
    /// The game's chat with Plati: a panel beside the screen where it is wide, a sheet on a phone.
    func gameChat(isPresented: Binding<Bool>, gameId: String, gameName: String) -> some View {
        modifier(GameChatPresentation(isPresented: isPresented, gameId: gameId, gameName: gameName))
    }
}
