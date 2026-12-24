import Foundation

/// What the path shows (docs/domains/screens.md §3.1), worked out without the screen: which games stand in
/// its row, which trophies are left and in what order, how a chapter's steps fold, and how a
/// step's text splits into what is read first and the rest.
public enum PathPlan {
    // MARK: Games

    /// A game as the path's row of games sees it.
    public struct Game: Sendable, Equatable {
        public let id: String
        public let isChasing: Bool
        /// Put off or refused by the person: not offered by itself.
        public let isShelved: Bool
        public let isPlatinumEarned: Bool
        /// Every trophy earned, the DLC's too.
        public let isCompleted: Bool
        public let lastPlayed: Date?

        public init(id: String, isChasing: Bool, isShelved: Bool, isPlatinumEarned: Bool, isCompleted: Bool, lastPlayed: Date?) {
            self.id = id
            self.isChasing = isChasing
            self.isShelved = isShelved
            self.isPlatinumEarned = isPlatinumEarned
            self.isCompleted = isCompleted
            self.lastPlayed = lastPlayed
        }
    }

    /// How many games the row shows, unless the person chases more.
    public static let gamesShown = 8

    /// The row's games: the chased ones, the one running on the console, then the unfinished ones
    /// played last; inside each part the latest played first.
    public static func games(_ games: [Game], runningId: String?, limit: Int = gamesShown) -> [String] {
        let byDate = games.enumerated()
            .filter { !$0.element.isCompleted }
            .sorted { left, right in
                let dates = (left.element.lastPlayed ?? .distantPast, right.element.lastPlayed ?? .distantPast)
                return dates.0 == dates.1 ? left.offset < right.offset : dates.0 > dates.1
            }
            .map(\.element)
        var ids = byDate.filter(\.isChasing).map(\.id)
        if let runningId, byDate.contains(where: { $0.id == runningId }), !ids.contains(runningId) {
            ids.append(runningId)
        }
        let recent = byDate
            .filter { !$0.isShelved && !$0.isPlatinumEarned && $0.lastPlayed != nil && !ids.contains($0.id) }
            .map(\.id)
        return ids + recent.prefix(max(0, limit - ids.count))
    }

    /// The game to open on: the one opened last while it is still in the row, else the first.
    public static func selected(in ids: [String], remembered: String?) -> String? {
        if let remembered, ids.contains(remembered) { return remembered }
        return ids.first
    }

    // MARK: Trophies

    /// A trophy still to earn on the way to the platinum.
    public struct Trophy: Sendable, Equatable {
        public let id: Int
        /// Percent of the players who have it.
        public let rate: Double?

        public init(id: Int, rate: Double?) {
            self.id = id
            self.rate = rate
        }
    }

    /// The order to earn them in: those that can be missed first (a guide says which), then the
    /// most common first, those with no share of players last.
    public static func trophies(_ trophies: [Trophy], missable: Set<Int> = []) -> [Int] {
        trophies.sorted { left, right in
            let canMiss = (missable.contains(left.id), missable.contains(right.id))
            if canMiss.0 != canMiss.1 { return canMiss.0 }
            let rates = (left.rate ?? -1, right.rate ?? -1)
            if rates.0 != rates.1 { return rates.0 > rates.1 }
            return left.id < right.id
        }
        .map(\.id)
    }

    /// How many of a long list to show before "N more": the limit, or everything where the button
    /// would hide a single row.
    public static func shown(of count: Int, limit: Int) -> Int {
        count <= limit + 1 ? count : limit
    }

    // MARK: Steps

    /// A chapter's steps on the path, by their place in it: the passed ones fold into one row, the
    /// first one not done is open, the rest follow.
    public struct Line: Sendable, Equatable {
        public let passed: [Int]
        public let current: Int?
        public let ahead: [Int]
    }

    public static func line(done: [Bool]) -> Line {
        let current = done.firstIndex(of: false)
        return Line(
            passed: done.indices.filter { done[$0] },
            current: current,
            ahead: done.indices.filter { !done[$0] && $0 != current }
        )
    }

    // MARK: A step's text

    /// A step's plain text in two parts: what is read at a glance, and the rest under it. Nothing
    /// is left out.
    public struct StepText: Sendable, Equatable {
        public let headline: String
        public let rest: String
    }

    /// Splits by sentences. The headline takes the first one, and the next while it is shorter
    /// than `minimum` ("The Gate Sentinel." says who, not what to do).
    public static func split(_ text: String, minimum: Int = 28) -> StepText {
        var sentences = Self.sentences(text)
        guard !sentences.isEmpty else { return StepText(headline: "", rest: "") }
        var headline = sentences.removeFirst()
        while headline.count < minimum, !sentences.isEmpty {
            headline += " " + sentences.removeFirst()
        }
        return StepText(headline: headline, rest: sentences.joined(separator: " "))
    }

    /// The text's sentences. A dot ends one only before a new sentence's first letter and not
    /// after a shortened word ("St. Denis", "ур. 20"); a new line always does.
    static func sentences(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        let characters = Array(text)
        func close() {
            let sentence = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if !sentence.isEmpty { result.append(sentence) }
            current = ""
        }
        for (index, character) in characters.enumerated() {
            if character.isNewline {
                close()
                continue
            }
            current.append(character)
            guard enders.contains(character) || closers.contains(character) else { continue }
            guard let end = current.last(where: { !closers.contains($0) }), enders.contains(end) else { continue }
            guard index + 1 < characters.count, characters[index + 1].isWhitespace,
                  let next = characters[(index + 1)...].first(where: { !$0.isWhitespace }) else { continue }
            guard next.isUppercase || next.isNumber || openers.contains(next) else { continue }
            if end == ".", isShortened(current) { continue }
            close()
        }
        close()
        return result
    }

    private static let enders: Set<Character> = [".", "!", "?", "…"]
    private static let closers: Set<Character> = ["»", "”", "\"", ")"]
    private static let openers: Set<Character> = ["«", "“", "\"", "("]
    /// Words that end with a dot in the middle of a sentence, in the languages of the walkthroughs.
    private static let shortened: Set<String> = [
        "ур", "ул", "им", "см", "стр", "гл", "рис", "др", "пр", "св", "напр", "мин", "сек",
        "st", "mt", "mr", "mrs", "ms", "dr", "vs", "lv", "lvl", "no", "ch", "eg", "ie", "sgt", "cpt", "lt",
    ]

    /// Whether the text ends with a shortened word or an initial and its dot.
    private static func isShortened(_ text: String) -> Bool {
        let word = text.dropLast().reversed().prefix { $0.isLetter }
        guard !word.isEmpty else { return false }
        return word.count == 1 && word.first?.isUppercase == true
            || shortened.contains(String(word.reversed()).lowercased())
    }
}
