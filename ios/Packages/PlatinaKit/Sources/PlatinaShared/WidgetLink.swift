import Foundation

/// Where a tap on a widget or the Live Activity leads: the app gets it in `onOpenURL`, so the tap
/// opens what the widget shows and not the screen the app was left on.
public enum WidgetLink: Equatable, Sendable {
    case game(String)
    case trophy(gameId: String, trophyId: Int)
    /// The game's step to do now, on the full screen.
    case steps(String)
    /// The running session.
    case session

    private static let scheme = "platina"

    public var url: URL? {
        var components = URLComponents()
        components.scheme = Self.scheme
        switch self {
        case .game(let id):
            components.host = "game"
            components.queryItems = [URLQueryItem(name: "id", value: id)]
        case .trophy(let gameId, let trophyId):
            components.host = "trophy"
            components.queryItems = [URLQueryItem(name: "id", value: gameId), URLQueryItem(name: "trophy", value: String(trophyId))]
        case .steps(let id):
            components.host = "steps"
            components.queryItems = [URLQueryItem(name: "id", value: id)]
        case .session:
            components.host = "session"
        }
        return components.url
    }

    /// Nil for any other address.
    public init?(_ url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme == Self.scheme else { return nil }
        let values = Dictionary(
            (components.queryItems ?? []).compactMap { item in item.value.map { (item.name, $0) } },
            uniquingKeysWith: { first, _ in first }
        )
        let id = values["id"].flatMap { $0.isEmpty ? nil : $0 }
        switch components.host {
        case "game":
            guard let id else { return nil }
            self = .game(id)
        case "trophy":
            guard let id, let trophyId = values["trophy"].flatMap({ Int($0) }) else { return nil }
            self = .trophy(gameId: id, trophyId: trophyId)
        case "steps":
            guard let id else { return nil }
            self = .steps(id)
        case "session":
            self = .session
        default:
            return nil
        }
    }
}
