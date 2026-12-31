import SwiftUI
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaCore
import PlatinaAssistant
import PlatinaStore

/// All the players' comments on a game (docs/domains/screens.md §3.10), the newest first, the answers under
/// theirs, and the field to write at the bottom. A comment's "…" takes back one's own, and reports or
/// hides somebody else's (App Review 1.2); the moderator removes and bans from it too.
struct CommentsView: View {
    let gameId: String

    @Environment(AppModel.self) private var app
    @State private var draft = ""
    /// Whom the next comment answers.
    @State private var answered: GameComment?
    @State private var isSending = false
    @State private var sendError: String?
    @State private var isShowingRules = ScreenshotDemo.screen == .commentRules
    @State private var isShowingReports = ScreenshotDemo.screen == .reports
    @State private var isLoadingMore = false
    @State private var moreFailed = false
    @State private var erased: GameComment?
    @State private var banned: GameComment?
    @State private var actionError: String?
    @State private var actionDone: String?
    @FocusState private var isWriting: Bool

    private var comments: CommentsService { app.comments }
    private var thread: CommentsService.Conversation { comments.thread(gameId) }
    private var isBanned: Bool { comments.standing?.banned == true }
    private var isModerator: Bool { comments.standing?.moderator == true }

    var body: some View {
        ScrollView {
            content
                .screenPadding()
                .readableWidth()
                .padding(.vertical, AppSpacing.lg)
        }
        .dsRefreshable { await comments.load(gameId, force: true) }
        .scrollDismissesKeyboard(.interactively)
        .scrollEdgeEffectStyle(.soft, for: .bottom)
        .safeAreaBar(edge: .bottom) { composer }
        .background(AppColors.Background.page)
        .navigationTitle(Text("comments.title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .task {
            draft = comments.draft(for: gameId)
            ProductAnalytics.shared.capture(.commentsOpened)
            await comments.load(gameId)
            await comments.refreshStanding()
        }
        .onDisappear { comments.keepDraft(draft, for: gameId) }
        .sheet(isPresented: $isShowingRules) {
            CommentRulesSheet(name: comments.ownName ?? "PSN", sends: !trimmed.isEmpty) {
                comments.acceptRules()
                // Opened to be read, not on the way to a comment: nothing to send.
                if !trimmed.isEmpty { send() }
            }
        }
        .sheet(isPresented: $isShowingReports) {
            Task { await comments.load(gameId, force: true) }
        } content: {
            ReportedCommentsView()
        }
        .messageBanner($actionError, type: .error)
        .messageBanner($actionDone, type: .success)
        .confirmationDialog(Text("comments.delete.confirm"), isPresented: isPresent($erased), titleVisibility: .visible, presenting: erased) { comment in
            Button(String(localized: "comments.delete"), role: .destructive) {
                act { try await comments.erase(comment, in: gameId) }
            }
        }
        .confirmationDialog(Text("comments.ban.confirm"), isPresented: isPresent($banned), titleVisibility: .visible, presenting: banned) { comment in
            Button(String(localized: "comments.ban"), role: .destructive) {
                act { try await comments.decide(comment.id, .ban) }
            }
        }
    }

    private func isPresent(_ comment: Binding<GameComment?>) -> Binding<Bool> {
        Binding(get: { comment.wrappedValue != nil }, set: { if !$0 { comment.wrappedValue = nil } })
    }

    // MARK: The thread

    @ViewBuilder
    private var content: some View {
        if thread.comments.isEmpty {
            switch thread.state {
            case .loading:
                VStack(spacing: AppSpacing.md) {
                    ForEach(0..<4, id: \.self) { _ in
                        CommentRowSkeleton()
                            .padding(AppSpacing.lg)
                            .cardStyle()
                    }
                }
            case .failed:
                EmptyState(
                    icon: "wifi.exclamationmark",
                    title: String(localized: "comments.failed.title"),
                    description: String(localized: "comments.failed.message"),
                    actionTitle: String(localized: "common.retry"),
                    action: { Task { await comments.load(gameId, force: true) } },
                    style: .error
                )
            case .loaded:
                EmptyState(
                    icon: "bubble.left.and.bubble.right",
                    title: String(localized: "comments.empty.title"),
                    description: String(localized: "comments.empty.message")
                )
            }
        } else {
            LazyVStack(spacing: AppSpacing.md) {
                ForEach(thread.comments) { comment in
                    VStack(alignment: .leading, spacing: AppSpacing.lg) {
                        row(comment)
                        ForEach(comment.replies) { reply in
                            row(reply)
                                .padding(.leading, AppSpacing.xxl)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(AppSpacing.lg)
                    .cardStyle()
                }
                LoadMoreFooter(state: moreState) { await loadMore() } placeholder: {
                    CommentRowSkeleton().padding(AppSpacing.lg)
                }
            }
            .animation(AppAnimation.gentleSpring, value: thread.comments)
        }
    }

    private var moreState: LoadMoreState {
        if isLoadingMore { return .loading }
        if moreFailed { return .failed(message: nil) }
        return thread.hasMore ? .more : .end
    }

    /// In a task of its own: the footer's goes with the footer, which gives way to placeholders.
    private func loadMore() async {
        guard !isLoadingMore else { return }
        isLoadingMore = true
        await Task {
            do {
                try await comments.loadMore(gameId)
                moreFailed = false
            } catch {
                moreFailed = true
            }
            isLoadingMore = false
        }.value
    }

    @ViewBuilder
    private func row(_ comment: GameComment) -> some View {
        if comment.isRemoved {
            Text("comments.removed")
                .font(AppTypography.bodySmall)
                .foregroundStyle(AppColors.Text.secondary)
        } else {
            CommentRow(
                author: comment.name,
                date: ScreenshotDemo.chatTime(comment.date),
                text: text(of: comment),
                avatar: CommentAvatar(comment: comment)
            ) {
                menu(comment)
            } actions: {
                if !isBanned {
                    Button {
                        answered = comment
                        isWriting = true
                    } label: {
                        Text("comments.reply")
                            .foregroundStyle(AppColors.Text.action)
                            .padding(.vertical, AppSpacing.xs)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// An answer to an answer names whom.
    private func text(of comment: GameComment) -> AttributedString {
        guard let answered = comment.answered else { return AttributedString(comment.text) }
        var name = AttributedString("\(answered), ")
        name.foregroundColor = AppColors.Text.secondary
        return name + AttributedString(comment.text)
    }

    private func menu(_ comment: GameComment) -> some View {
        Menu {
            if comment.author == comments.ownAuthor {
                Button(role: .destructive) {
                    erased = comment
                } label: {
                    Label(String(localized: "comments.delete"), symbol: "trash")
                }
            } else {
                Menu {
                    ForEach(CommentReport.offered, id: \.self) { reason in
                        Button(reason.title) {
                            comments.report(comment, reason: reason)
                            actionDone = String(localized: "comments.report.done")
                        }
                    }
                } label: {
                    Label(String(localized: "comments.report"), symbol: "flag")
                }
                Button {
                    comments.block(authorOf: comment)
                    actionDone = String(localized: "comments.block.done \(comment.name)")
                } label: {
                    Label(String(localized: "comments.block"), symbol: "person.slash")
                }
                if isModerator {
                    Divider()
                    Button(role: .destructive) {
                        act { try await comments.decide(comment.id, .remove) }
                    } label: {
                        Label(String(localized: "comments.remove"), symbol: "trash")
                    }
                    Button(role: .destructive) {
                        banned = comment
                    } label: {
                        Label(String(localized: "comments.ban"), symbol: "nosign")
                    }
                }
            }
        } label: {
            Icon("ellipsis", size: AppIconSize.sm, tint: .monochrome(AppColors.Text.secondary))
                .frame(width: AppIconSize.xl, height: AppIconSize.lg)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text("comments.more"))
    }

    /// Something done to a comment on the server; a banner says if it did not work.
    private func act(_ work: @escaping () async throws -> Void) {
        Task {
            do {
                try await work()
            } catch {
                actionError = CommentText.message(for: error)
            }
        }
    }

    // MARK: Writing

    private var composer: some View {
        MessageComposer(
            text: $draft,
            placeholder: String(localized: isBanned ? "comments.banned" : answered == nil ? "comments.placeholder" : "comments.placeholder.reply"),
            quote: answered.map { MessageQuote(title: String(localized: "comments.replyTo \($0.name)"), text: $0.text) },
            isSending: isSending,
            errorMessage: sendError,
            limit: CommentsService.maxLength,
            focus: $isWriting,
            onCancelQuote: { answered = nil },
            onSend: {
                if comments.hasAcceptedRules { send() } else { isShowingRules = true }
            }
        )
        .disabled(isBanned)
        .screenPadding()
        .readableWidth()
        .padding(.bottom, AppSpacing.sm)
        .onChange(of: draft) { sendError = nil }
    }

    private var trimmed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func send() {
        let text = trimmed
        let target = answered
        guard !text.isEmpty, !isSending else { return }
        isSending = true
        sendError = nil
        Task {
            defer { isSending = false }
            do {
                try await comments.write(text, about: gameId, answering: target)
                draft = ""
                answered = nil
                isWriting = false
                ProductAnalytics.shared.capture(.commentSent(isReply: target != nil))
                AccessibilityAnnouncer.announce(String(localized: "comments.sent"))
            } catch {
                sendError = CommentText.message(for: error)
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if isModerator {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isShowingReports = true
                } label: {
                    Label(String(localized: "comments.reports.title"), symbol: "flag")
                }
                .badge(comments.standing?.waiting ?? 0)
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                isShowingRules = true
            } label: {
                Label(String(localized: "comments.rules.title"), symbol: "info.circle")
            }
        }
    }
}

/// The writer's initials, with a platinum cup on them for someone who has this game's platinum.
private struct CommentAvatar: View {
    let comment: GameComment

    var body: some View {
        Avatar(name: comment.name, size: CommentRowMetrics.avatarSize)
            .overlay(alignment: .bottomTrailing) {
                if comment.hasPlatinum {
                    Icon(TrophyType.platinum.systemImage, size: AppIconSize.xs, tint: .monochrome(TrophyType.platinum.color))
                        .padding(AppSpacing.xxs)
                        .background(.surfaceBackground, in: Circle())
                        .offset(x: AppSpacing.xs, y: AppSpacing.xs)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("comments.hasPlatinum"))
            .accessibilityHidden(!comment.hasPlatinum)
    }
}

extension CommentReport {
    /// The reasons a person picks from; a block tells its own.
    static let offered: [CommentReport] = [.abuse, .spam, .spoiler, .other]

    var title: String {
        switch self {
        case .abuse: String(localized: "comments.report.abuse")
        case .spam: String(localized: "comments.report.spam")
        case .spoiler: String(localized: "comments.report.spoiler")
        case .other: String(localized: "comments.report.other")
        case .block: String(localized: "comments.report.block")
        }
    }
}

enum CommentText {
    /// Why it did not work, and what to do.
    static func message(for error: any Error) -> String {
        guard let refusal = error as? CommentRefusal else { return String(localized: "comments.error.generic") }
        return switch refusal {
        case .words: String(localized: "comments.error.words")
        case .link: String(localized: "comments.error.link")
        case .long: String(localized: "comments.error.long")
        case .empty: String(localized: "comments.error.empty")
        case .tooSoon: String(localized: "comments.error.tooSoon")
        case .tooMany: String(localized: "comments.error.tooMany")
        case .fullThread: String(localized: "comments.error.fullThread")
        case .banned: String(localized: "comments.banned")
        case .gone: String(localized: "comments.error.gone")
        }
    }
}
