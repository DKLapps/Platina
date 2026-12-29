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
    /// The note as last read or saved: only what the person typed here is written back.
    @State private var savedNote = ""

    var body: some View {
        FormSection(header: String(localized: "session.note.header"), footer: String(localized: "session.note.footer")) {
            FormTextField(
                text: $note,
                placeholder: String(localized: "session.note.placeholder"),
                style: .rowMultiline(min: 2, max: 6)
            )
        }
        .onAppear { take(session.note) }
        // Written meanwhile on another screen or device.
        .onChange(of: session.note) { _, written in
            if note == savedNote { take(written) }
        }
        // Saved after a pause in typing, as the running session's.
        .task(id: note) {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            save()
        }
        .onDisappear { save() }
    }

    private func take(_ written: String) {
        note = written
        savedNote = written
    }

    private func save() {
        // Two devices' entries of one evening become one: the other may be gone by now.
        guard note != savedNote, !session.isDeleted, session.modelContext != nil else { return }
        savedNote = note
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
