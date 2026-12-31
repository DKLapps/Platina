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
    @State private var banned: ReportedComment?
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
        .confirmationDialog(
            Text("comments.ban.confirm"),
            isPresented: Binding(get: { banned != nil }, set: { if !$0 { banned = nil } }),
            titleVisibility: .visible,
            presenting: banned
        ) { report in
            Button(String(localized: "comments.ban"), role: .destructive) { decide(report, .ban) }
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
                DSButton(String(localized: "comments.keep"), appearance: .secondary, role: .neutral, size: .small) { decide(report, .keep) }
                DSButton(String(localized: "comments.remove.short"), appearance: .secondary, role: .destructive, size: .small) { decide(report, .remove) }
                Spacer(minLength: 0)
                DSButton(String(localized: "comments.ban.short"), appearance: .flat, role: .destructive, size: .small) { banned = report }
            }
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

    private func decide(_ report: ReportedComment, _ decision: CommentDecision) {
        Task {
            do {
                try await app.comments.decide(report.id, decision)
                await load()
            } catch {
                actionError = CommentText.message(for: error)
            }
        }
    }
}
