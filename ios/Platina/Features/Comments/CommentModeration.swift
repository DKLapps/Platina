import SwiftUI
import DesignTokens
import DesignSupport
import DesignComponents
import PlatinaAssistant
import PlatinaStore

/// The authors the person has blocked, from Settings: a tap on "Unblock" brings their comments back.
struct BlockedAuthorsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            Group {
                if app.comments.blocked.isEmpty {
                    EmptyState(icon: "person.slash", title: String(localized: "comments.blocked.empty"))
                } else {
                    CardList(app.comments.blocked, layout: .section) { (author: CommentsService.Blocked) in
                        PersonRow(name: author.name, avatar: Avatar(name: author.name)) {
                            DSButton(String(localized: "comments.unblock"), appearance: .secondary, role: .neutral, size: .small) {
                                app.comments.unblock(author)
                            }
                        }
                        .padding(.vertical, AppSpacing.md)
                    }
                }
            }
            .screenPadding()
            .readableWidth()
            .padding(.vertical, AppSpacing.lg)
        }
        .background(AppColors.Background.page)
        .navigationTitle(Text("comments.blocked.title"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The reported comments, for the app's moderator alone (the server says who that is): leave one, take
/// it away, or ban its author with everything they wrote.
struct ReportedCommentsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var reports: [ReportedComment]?
    @State private var isFailed = false
    @State private var question: CommentQuestion?
    /// The reports whose decision is on its way.
    @State private var deciding: Set<Int> = []
    @State private var actionError: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                content
                    .screenPadding()
                    .readableWidth()
                    .padding(.vertical, AppSpacing.lg)
            }
            .dsRefreshable { await load() }
            .background(AppColors.Background.page)
            .navigationTitle(Text("comments.reports.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Label(String(localized: "common.close"), symbol: "xmark")
                    }
                }
            }
        }
        .task { await load() }
        .messageBanner($actionError, type: .error)
        .commentQuestion($question) { question in
            switch question {
            case .remove(let id): decide(id, .remove)
            case .ban(let id, _): decide(id, .ban)
            case .erase, .block: break
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let reports {
            if reports.isEmpty {
                EmptyState(icon: "checkmark.seal", title: String(localized: "comments.reports.empty"))
            } else {
                LazyVStack(spacing: AppSpacing.md) {
                    ForEach(reports) { report in
                        card(report)
                    }
                }
                .animation(AppAnimation.gentleSpring, value: reports)
            }
        } else if isFailed {
            EmptyState(
                icon: "wifi.exclamationmark",
                title: String(localized: "comments.failed.title"),
                actionTitle: String(localized: "common.retry"),
                action: { Task { await load() } },
                style: .error
            )
        } else {
            CardListSkeleton(count: 3)
        }
    }

    private func card(_ report: ReportedComment) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text(verbatim: report.gameName)
                .font(AppTypography.caption)
                .foregroundStyle(AppColors.Text.secondary)
            CommentRow(author: report.name, date: report.date, text: AttributedString(report.text))
            MetaLine(facts(report))
                .font(AppTypography.caption)
            HStack(spacing: AppSpacing.sm) {
                DSButton(String(localized: "comments.keep"), appearance: .secondary, role: .neutral, size: .small) { decide(report.id, .keep) }
                DSButton(String(localized: "comments.remove.short"), appearance: .secondary, role: .destructive, size: .small) { question = .remove(report.id) }
                Spacer(minLength: 0)
                DSButton(String(localized: "comments.ban.short"), appearance: .flat, role: .destructive, size: .small) { question = .ban(report.id, name: report.name) }
            }
            .disabled(deciding.contains(report.id))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppSpacing.lg)
        .cardStyle()
    }

    /// "Hidden · Insult or threat: 2 · Spam: 1".
    private func facts(_ report: ReportedComment) -> [MetaItem] {
        let reasons = CommentReport.allCases.compactMap { reason -> MetaItem? in
            guard let count = report.reasons[reason.rawValue], count > 0 else { return nil }
            return .text("\(reason.title): \(count.formatted())")
        }
        return (report.hidden ? [.text(String(localized: "comments.reports.hidden"))] : []) + reasons
    }

    private func load() async {
        do {
            reports = try await app.comments.reportedComments()
            isFailed = false
        } catch {
            isFailed = reports == nil
        }
    }

    private func decide(_ id: Int, _ decision: CommentDecision) {
        guard deciding.insert(id).inserted else { return }
        Task {
            defer { deciding.remove(id) }
            do {
                try await app.comments.decide(id, decision)
                reports?.removeAll { $0.id == id }
                await load()
            } catch CommentRefusal.gone {
                reports?.removeAll { $0.id == id }
            } catch {
                actionError = CommentText.message(for: error)
            }
        }
    }
}

/// What cannot be taken back, or changes what the person sees, is asked about first.
enum CommentQuestion: Equatable {
    case erase(GameComment)
    case block(GameComment)
    /// The moderator's.
    case remove(Int)
    case ban(Int, name: String)

    var title: String {
        switch self {
        case .erase: String(localized: "comments.delete.confirm")
        case .block(let comment): String(localized: "comments.block.confirm \(comment.name)")
        case .remove: String(localized: "comments.remove.confirm")
        case .ban(_, let name): String(localized: "comments.ban.confirm \(name)")
        }
    }

    var action: String {
        switch self {
        case .erase: String(localized: "comments.delete")
        case .block: String(localized: "comments.block.short")
        case .remove: String(localized: "comments.remove.short")
        case .ban: String(localized: "comments.ban.short")
        }
    }
}

extension View {
    /// Asks the question; its button answers it.
    func commentQuestion(_ question: Binding<CommentQuestion?>, onConfirm: @escaping (CommentQuestion) -> Void) -> some View {
        confirmationDialog(
            Text(verbatim: question.wrappedValue?.title ?? ""),
            isPresented: Binding(get: { question.wrappedValue != nil }, set: { if !$0 { question.wrappedValue = nil } }),
            titleVisibility: .visible,
            presenting: question.wrappedValue
        ) { asked in
            Button(asked.action, role: .destructive) { onConfirm(asked) }
        }
    }
}
