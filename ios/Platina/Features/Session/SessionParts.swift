import SwiftUI
import DesignTokens
import DesignSupport
import DesignComponents
import PlatinaStore
import PlatinaAssistant

/// "Where I stopped" of a finished session, written here too: the session's summary and its day in
/// the journal.
struct SessionNoteSection: View {
    let session: PlaySessionRecord
    @Environment(AppModel.self) private var app
    @State private var note = ""

    var body: some View {
        FormSection(header: String(localized: "session.note.header"), footer: String(localized: "session.note.footer")) {
            FormTextField(
                text: $note,
                placeholder: String(localized: "session.note.placeholder"),
                style: .rowMultiline(min: 2, max: 6)
            )
        }
        .onAppear { note = session.note }
        // Saved after a pause in typing, as the running session's.
        .task(id: note) {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            save()
        }
        .onDisappear { save() }
    }

    private func save() {
        guard note != session.note else { return }
        try? app.store.setNote(note, for: session)
    }
}

/// Plati's summary of a finished session, or the button that asks for it.
struct SessionPlatiSection: View {
    let session: PlaySessionRecord
    @Environment(AppModel.self) private var app
    @State private var isSummarizing = false
    @AppStorage(AIConsent.key) private var sendsData = false
    @State private var isShowingAISettings = false

    var body: some View {
        if let summary = session.summary {
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                SectionHeader(String(localized: "session.summary.plati"), systemImage: "sparkles")
                ArticleBody(Self.blocks(summary: summary, nextSteps: session.nextSteps))
            }
        } else if app.assistant.isConfigured, PlatiAvailability.current.canWrite {
            DSButton(
                String(localized: "session.summary.ask"),
                systemImage: "sparkles",
                appearance: .secondary,
                fullWidth: true,
                isLoading: isSummarizing
            ) {
                guard sendsData else { return isShowingAISettings = true }
                isSummarizing = true
                Task {
                    await app.assistant.summarizeSession(session)
                    isSummarizing = false
                }
            }
            .aiSettings(isPresented: $isShowingAISettings)
        }
    }

    private static func blocks(summary: String, nextSteps: String?) -> [ArticleBody.Block] {
        var blocks: [ArticleBody.Block] = [.paragraph(summary)]
        if let nextSteps, !nextSteps.isEmpty {
            blocks.append(.note(nextSteps))
        }
        return blocks
    }
}
