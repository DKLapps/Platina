import AppIntents
import Foundation

// In both the app and the widget extension (project.yml): the Control Center's button runs this
// intent, and the system opens the app with it only when the intent is in both targets.

/// What the app does when a session is asked for outside it (the Control Center, the lock
/// screen's buttons, the Action button). The app sets it at launch.
@MainActor
enum SessionIntentHandler {
    /// Starts a session, or shows the running one.
    static var start: (() -> Void)? {
        didSet {
            // Asked before the app was ready (a cold launch): done as soon as it is.
            if isPending, let start {
                isPending = false
                start()
            }
        }
    }

    static var isPending = false
}

/// Opens the app on a session: the running one, or a new one in the game the person plays.
struct StartSessionIntent: AppIntent {
    static let title: LocalizedStringResource = "intent.startSession.title"
    static let description = IntentDescription("intent.startSession.description")
    static let openAppWhenRun = true

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        if let start = SessionIntentHandler.start {
            start()
        } else {
            SessionIntentHandler.isPending = true
        }
        return .result()
    }
}
