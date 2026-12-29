import Foundation
import PSNKit

/// A day in a game: how long it was played and what was earned (docs/domains/screens.md §3.5). A
/// row of the profile's journal and the screen it opens.
public struct JournalDay: Sendable, Hashable, Identifiable {
    /// Which day of which game: what a screen of the day is opened by.
    public struct Key: Sendable, Hashable {
        public let gameId: String
        /// The day's first moment.
        public let day: Date

        public init(gameId: String, day: Date) {
            self.gameId = gameId
            self.day = day
        }
    }

    public let id: Key
    public let gameName: String
    /// The day's sessions, the first one first; none where only the trophies are known.
    public let sessions: [JournalDays.Session]
    /// What was earned that day, the first one first.
    public let trophies: [EarnedTrophy]

    public var gameId: String { id.gameId }
    public var day: Date { id.day }
    public var seconds: Double { sessions.reduce(0) { $0 + $1.seconds } }
    /// Where the person stopped, as they last wrote it that day.
    public var note: String? { sessions.last(where: { !$0.note.isEmpty })?.note }

    /// The day's last moment known: what the journal is ordered by.
    public var latest: Date {
        [sessions.last?.endedAt, trophies.last?.earnedAt].compactMap { $0 }.max() ?? day
    }

    /// The cups of the day's trophies for a row, the best metal first, no more than `limit`.
    public func cups(limit: Int = 3) -> [TrophyType] {
        Array(trophies.map(\.type).sorted().prefix(limit))
    }
}

/// The journal: the play sessions and the earned trophies brought together, a line for a day in a
/// game. The sessions began with the app; the trophies go back as far as PSN remembers.
public enum JournalDays {
    /// A finished session, as the journal needs it.
    public struct Session: Sendable, Hashable, Identifiable {
        public let id: String
        public let gameId: String
        public let gameName: String
        public let startedAt: Date
        public let endedAt: Date
        public let seconds: Double
        public let trophyIds: [Int]
        public let note: String

        public init(
            id: String, gameId: String, gameName: String, startedAt: Date, endedAt: Date, seconds: Double,
            trophyIds: [Int], note: String
        ) {
            self.id = id
            self.gameId = gameId
            self.gameName = gameName
            self.startedAt = startedAt
            self.endedAt = endedAt
            self.seconds = seconds
            self.trophyIds = trophyIds
            self.note = note
        }
    }

    /// The days, the latest first. A session belongs to the day it began, past midnight too, and a
    /// trophy it brought stays with it; any other trophy goes by its own date. So does one earned
    /// before the session's day: with the app closed for a few evenings, one session stands for all
    /// of them, placed at the last (`PlayJournal`).
    public static func make(
        sessions: [Session],
        trophies: [EarnedTrophy],
        calendar: Calendar = .current
    ) -> [JournalDay] {
        var played: [JournalDay.Key: [Session]] = [:]
        var dayOfTrophy: [String: JournalDay.Key] = [:]
        for session in sessions {
            let key = JournalDay.Key(gameId: session.gameId, day: calendar.startOfDay(for: session.startedAt))
            played[key, default: []].append(session)
            for trophyId in session.trophyIds { dayOfTrophy["\(session.gameId)#\(trophyId)"] = key }
        }
        var earned: [JournalDay.Key: [EarnedTrophy]] = [:]
        for trophy in trophies {
            let session = dayOfTrophy[trophy.id].flatMap { trophy.earnedAt >= $0.day ? $0 : nil }
            let key = session ?? JournalDay.Key(gameId: trophy.gameId, day: calendar.startOfDay(for: trophy.earnedAt))
            earned[key, default: []].append(trophy)
        }
        return Set(played.keys).union(earned.keys)
            .map { key in
                let sessions = (played[key] ?? []).sorted { $0.startedAt < $1.startedAt }
                let trophies = (earned[key] ?? []).sorted { ($0.earnedAt, $0.trophyId) < ($1.earnedAt, $1.trophyId) }
                return JournalDay(
                    id: key,
                    gameName: sessions.last?.gameName ?? trophies.first?.gameName ?? "",
                    sessions: sessions,
                    trophies: trophies
                )
            }
            .sorted { ($0.day, $0.latest, $0.gameId) > ($1.day, $1.latest, $1.gameId) }
    }

    /// A month of the journal.
    public struct Month: Sendable, Hashable, Identifiable {
        /// The month's first moment.
        public let id: Date
        public let days: [JournalDay]
    }

    /// The days by month, in the order they come.
    public static func months(_ days: [JournalDay], calendar: Calendar = .current) -> [Month] {
        var months: [(id: Date, days: [JournalDay])] = []
        for day in days {
            let month = calendar.dateInterval(of: .month, for: day.day)?.start ?? day.day
            if months.last?.id == month {
                months[months.count - 1].days.append(day)
            } else {
                months.append((month, [day]))
            }
        }
        return months.map { Month(id: $0.id, days: $0.days) }
    }
}

/// The platinums of one year: a shelf's section.
public struct PlatinumYear: Sendable, Hashable, Identifiable {
    public let id: Int
    public let platinums: [EarnedTrophy]

    /// The years with a platinum, the latest first; the platinums keep their order.
    public static func make(_ platinums: [EarnedTrophy], calendar: Calendar = .current) -> [PlatinumYear] {
        Dictionary(grouping: platinums) { calendar.component(.year, from: $0.earnedAt) }
            .sorted { $0.key > $1.key }
            .map { PlatinumYear(id: $0.key, platinums: $0.value) }
    }
}
