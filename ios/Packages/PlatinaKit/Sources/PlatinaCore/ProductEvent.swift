import Foundation
import PSNKit

/// What the anonymous statistics count (docs/domains/analytics.md): a fixed list, each event with
/// properties from fixed lists. The app hands them to PostHog (`ProductAnalytics`). Never here: a
/// game's or a trophy's name or id, a message's text, a PSN name, a token.
///
/// The names are the standard of the owner's apps where one exists (`onboarding_done`, `app_error`,
/// `paywall` with its `paywall_*` properties): Warehouse and the shared funnels read them.
public enum ProductEvent: Equatable, Sendable {
    /// The first launch is over: signed in, the first library loaded, notifications asked about
    /// (`NotificationQuestion`). Once per install.
    case onboardingDone
    /// The answer to iOS's notification prompt, or "Not now" to the app's own question.
    case notifications(NotificationAnswer)
    /// A way in to PSN was opened.
    case signInStarted(SignInMethod)
    /// Signed in to PSN.
    case signedIn(SignInMethod)
    /// The first sync with PSN finished: the person sees their games (once per install).
    case libraryLoaded
    /// A game's screen, and whether it is a PS5 or a PS4 game.
    case gameOpened(isPS4: Bool)
    case trophyOpened
    /// A guide, a walkthrough or a chapter opened by the person.
    case guideOpened(GuideKind)
    /// Plati's server was asked to build one (by the person or by Plati for an answer).
    case guideRequested(GuideKind)
    case guideReady(GuideKind)
    case guideFailed(GuideKind, reason: String)
    /// A walkthrough's step ticked.
    case stepDone
    /// A message to Plati.
    case platiMessage(PlatiPlace, hasPhoto: Bool)
    /// How Plati's turn ended: `answered`, or the failure's code (`pro`: the free limit).
    case platiAnswer(PlatiPlace, result: String)
    case yearReview(YearReviewStep)
    /// Trophy notifications from the server turned on or off, or refused.
    case trophyAlerts(TrophyAlertsStep)
    /// A tap on a trophy notification.
    case notificationOpened
    /// A step of Platina Pro's screen: what opened it, and the plan once one is chosen.
    case paywall(PaywallStep, source: PaywallSource, plan: PaywallPlan?)
    /// Platina Pro bought; `isTrial`: its free days started.
    case proPurchased(PaywallPlan, isTrial: Bool)
    /// A play session started.
    case sessionStarted
    /// The question how hard a platinum was came on the screen, or the invitation to the set.
    case ratingShown(RatingPlace)
    /// A platinum rated.
    case ratingGiven(RatingPlace)
    /// The set of old platinums closed: how many of them were rated.
    case ratingDeckClosed(rated: Int)
    /// A game's comments opened.
    case commentsOpened
    /// A comment written, or an answer to one.
    case commentSent(isReply: Bool)

    public enum RatingPlace: String, Sendable, CaseIterable {
        /// Right after the platinum.
        case moment
        /// The set of old platinums, and the card that opens it.
        case deck, invite
        /// The game's screen.
        case game
    }

    public enum NotificationAnswer: String, Sendable, CaseIterable {
        case granted, denied, later
    }

    public enum SignInMethod: String, Sendable, CaseIterable {
        /// Sony's page in the app.
        case sony
        /// The token pasted by hand.
        case npsso
    }

    public enum GuideKind: String, Sendable, CaseIterable {
        case guide, walkthrough, chapter
    }

    public enum PlatiPlace: String, Sendable, CaseIterable {
        /// The Plati tab.
        case general
        /// A game's own conversation.
        case game
    }

    public enum YearReviewStep: String, Sendable, CaseIterable {
        case opened
        /// The picture to share came on the screen.
        case share
    }

    public enum TrophyAlertsStep: String, Sendable, CaseIterable {
        case on, off, failed
    }

    /// The same steps as Tenra's `paywall`. `shown` when the screen opens, `ready` once the prices
    /// are on it.
    public enum PaywallStep: String, Sendable, CaseIterable {
        case shown, ready, closed
        case purchaseStarted = "purchase_started"
        case purchased, cancelled, pending, failed, restored
    }

    public var name: String {
        switch self {
        case .onboardingDone: "onboarding_done"
        case .notifications: "notifications"
        case .signInStarted: "sign_in_started"
        case .signedIn: "psn_signed_in"
        case .libraryLoaded: "library_loaded"
        case .gameOpened: "game_opened"
        case .trophyOpened: "trophy_opened"
        case .guideOpened: "guide_opened"
        case .guideRequested: "guide_requested"
        case .guideReady: "guide_ready"
        case .guideFailed: "guide_failed"
        case .stepDone: "step_done"
        case .platiMessage: "plati_message"
        case .platiAnswer: "plati_answer"
        case .yearReview: "year_review"
        case .trophyAlerts: "trophy_alerts"
        case .notificationOpened: "notification_opened"
        case .paywall: "paywall"
        case .proPurchased: "pro_purchased"
        case .sessionStarted: "session_started"
        case .ratingShown: "rating_shown"
        case .ratingGiven: "rating_given"
        case .ratingDeckClosed: "rating_deck_closed"
        case .commentsOpened: "comments_opened"
        case .commentSent: "comment_sent"
        }
    }

    /// Strings only: `"true"` and `"false"` read the same in a filter as the booleans would, and
    /// everything free-form goes through `safeToken`.
    public var properties: [String: String] {
        switch self {
        case .onboardingDone, .libraryLoaded, .trophyOpened, .stepDone, .notificationOpened, .sessionStarted, .commentsOpened:
            [:]
        case .notifications(let answer):
            ["answer": answer.rawValue]
        case .signInStarted(let method), .signedIn(let method):
            ["method": method.rawValue]
        case .gameOpened(let isPS4):
            ["platform": isPS4 ? "ps4" : "ps5"]
        case .guideOpened(let kind), .guideRequested(let kind), .guideReady(let kind):
            ["kind": kind.rawValue]
        case .guideFailed(let kind, let reason):
            ["kind": kind.rawValue, "reason": Self.safeToken(reason)]
        case .platiMessage(let place, let hasPhoto):
            ["place": place.rawValue, "photo": String(hasPhoto)]
        case .platiAnswer(let place, let result):
            ["place": place.rawValue, "result": Self.safeToken(result)]
        case .yearReview(let step):
            ["step": step.rawValue]
        case .trophyAlerts(let step):
            ["state": step.rawValue]
        case .paywall(let step, let source, let plan):
            ["paywall_step": step.rawValue, "paywall_source": source.rawValue, "paywall_plan": plan?.rawValue ?? "none"]
        case .proPurchased(let plan, let isTrial):
            ["plan": plan.rawValue, "trial": String(isTrial)]
        case .ratingShown(let place), .ratingGiven(let place):
            ["place": place.rawValue]
        case .ratingDeckClosed(let rated):
            ["rated": Self.ratedBucket(rated)]
        case .commentSent(let isReply):
            ["reply": String(isReply)]
        }
    }

    /// The set's result in a word: five and more is what the plan waits for.
    static func ratedBucket(_ rated: Int) -> String {
        switch rated {
        case ...0: "0"
        case ..<5: "1-4"
        case ..<10: "5-9"
        default: "10+"
        }
    }

    /// A code from the app or its server, a type's name or an error's domain: ASCII letters, digits
    /// and `._-:`, at most 80, so nothing the person typed can ride along.
    public static func safeToken(_ raw: String) -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-:")
        let kept: String.UnicodeScalarView = raw.unicodeScalars.filter { allowed.contains($0) }
        return String(String(kept).prefix(80))
    }
}

/// What opened Platina Pro's screen.
public enum PaywallSource: String, Sendable, CaseIterable {
    case settings
    /// Plati's free questions are used up.
    case plati
    /// The free game for guides is used up: at a guide, a walkthrough's plan or a chapter's steps.
    case guide, walkthrough, chapter
}

/// Platina Pro's plans, by the App Store's product.
public enum PaywallPlan: String, Sendable, CaseIterable {
    case monthly
    case annual

    public init(productId: String) {
        self = productId.hasSuffix(".monthly") ? .monthly : .annual
    }
}

/// What the person has now: it goes with every event, so a chart can be split by it.
public enum ProTier: String, Sendable, CaseIterable {
    case free, trial, pro
}

extension PSNError {
    /// The error in a word for the statistics: its case and status, never PSN's message.
    public var analyticsReason: String {
        switch self {
        case .notSignedIn: "not_signed_in"
        case .sessionExpired: "session_expired"
        case .invalidNPSSO: "invalid_npsso"
        case .authorizationFailed: "authorization_failed"
        case .http(let status, _, _): "http_\(status)"
        case .rateLimited: "rate_limited"
        case .decoding: "decoding"
        case .offline: "offline"
        case .transport: "transport"
        }
    }
}
