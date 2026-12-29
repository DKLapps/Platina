import AppIntents
import SwiftUI
import WidgetKit
import DesignTokens
import DesignSupport
import PlatinaShared

// The lock screen and Control Center (1.2): the walkthrough's step to do now, with its ✓, and a
// button that opens a session. Both read the snapshot the app writes (WidgetSnapshot).

// MARK: - The step to do now

/// The walkthrough's step to do now on the lock screen: the session's game, or else the game
/// played last that has a walkthrough. The ✓ ticks it without opening the app.
struct CurrentStepWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CurrentStep", provider: SnapshotProvider()) { entry in
            CurrentStepView(entry: entry)
                .widgetURL(entry.snapshot?.step.flatMap { WidgetLink.steps($0.gameId).url })
                .containerBackground(AppColors.Background.page, for: .widget)
        }
        .configurationDisplayName(Text(verbatim: "Platina"))
        .supportedFamilies([.accessoryRectangular, .accessoryInline, .systemSmall])
    }
}

private struct CurrentStepView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let snapshot = entry.snapshot, let step = snapshot.step {
            switch family {
            case .accessoryInline:
                Text(verbatim: step.text)
            case .accessoryRectangular:
                HStack(alignment: .center, spacing: AppSpacing.xs) {
                    VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                        Text(verbatim: step.gameName)
                            .font(AppTypography.caption2)
                            .fontWeight(.semibold)
                            .lineLimit(1)
                        Text(verbatim: step.text)
                            .font(AppTypography.caption)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 0)
                    DoneButton(step: step, label: snapshot.title("stepDone"))
                }
            default:
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    StepHeader(title: snapshot.title("step"))
                    Text(verbatim: step.chapterText)
                        .font(AppTypography.caption2)
                        .foregroundStyle(AppColors.Text.secondary)
                        .lineLimit(1)
                    Text(verbatim: step.text)
                        .font(AppTypography.caption)
                        .fontWeight(.semibold)
                        .lineLimit(3)
                    Spacer(minLength: 0)
                    HStack {
                        Text(verbatim: step.gameName)
                            .font(AppTypography.caption2)
                            .foregroundStyle(AppColors.Text.secondary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        DoneButton(step: step, label: snapshot.title("stepDone"))
                    }
                }
            }
        } else {
            let text = entry.snapshot?.title("stepEmpty")
            switch family {
            case .accessoryInline:
                Text(verbatim: text ?? "Platina")
            default:
                VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                    Image(symbol: "map")
                        .foregroundStyle(AppColors.accent)
                    Text(verbatim: text ?? "Platina")
                        .font(AppTypography.caption)
                        .foregroundStyle(AppColors.Text.secondary)
                        .lineLimit(3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

private struct StepHeader: View {
    let title: String

    var body: some View {
        Label {
            Text(verbatim: title).lineLimit(1)
        } icon: {
            Image(symbol: "map.fill").foregroundStyle(AppColors.accent)
        }
        .font(AppTypography.caption)
        .foregroundStyle(AppColors.Text.secondary)
    }
}

/// The ✓: the same intent as the Live Activity's, run in the app.
private struct DoneButton: View {
    let step: WidgetSnapshot.Step
    let label: String

    var body: some View {
        Button(intent: CompleteStepIntent(gameId: step.gameId, chapterId: step.chapterId, stepId: step.stepId)) {
            Image(symbol: "checkmark.circle.fill")
                .font(AppTypography.h3)
                .foregroundStyle(AppColors.accent)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: label))
    }
}

// MARK: - Control Center

/// "What's next" in Control Center, on the lock screen and on the Action button: opens the app on
/// the step to do now, in the running session's game or else in the one the person plays.
struct SessionControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "dakacom.Platina.Session", provider: SessionControlProvider()) { value in
            ControlWidgetButton(action: StartSessionIntent()) {
                // Control Center draws only Apple's symbols, as Siri does (CLAUDE.md, DesignKit).
                Label(value.title, systemImage: value.isRunning ? "gamecontroller.fill" : "arrow.forward.circle.fill") // design-lint:ignore Control Center draws only Apple symbols
            }
        }
        .displayName("control.session.name")
        .description("control.session.description")
    }
}

struct SessionControlValue {
    let title: String
    let isRunning: Bool
}

struct SessionControlProvider: ControlValueProvider {
    var previewValue: SessionControlValue {
        SessionControlValue(title: String(localized: "control.session.name"), isRunning: false)
    }

    func currentValue() async throws -> SessionControlValue {
        let snapshot = WidgetSnapshotStore.read()
        let session = snapshot?.session
        let title: String
        if let session, let snapshot {
            // "What's next: Astro Bot".
            title = "\(snapshot.title("sessionStart")): \(session.gameName)"
        } else {
            title = String(localized: "control.session.name")
        }
        return SessionControlValue(title: title, isRunning: session?.isRunning == true)
    }
}
