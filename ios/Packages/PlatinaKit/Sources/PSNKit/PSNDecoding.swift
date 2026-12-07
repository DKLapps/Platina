import Foundation

/// Dates and durations as PSN writes them.
public enum PSNDate {
    /// `2015-07-10T19:40:19Z`, `2024-08-03T19:28:27.12Z`, `2023-01-05T10:00:00.000+00:00`: the
    /// fraction of a second has any number of digits, or none.
    public static func parse(_ string: String) -> Date? {
        var whole = string
        var fraction: Double = 0
        if let dot = string.firstIndex(of: ".") {
            let afterDot = string.index(after: dot)
            let zoneStart = string[afterDot...].firstIndex { !$0.isNumber } ?? string.endIndex
            let digits = string[afterDot..<zoneStart]
            fraction = Double("0." + digits) ?? 0
            whole = String(string[..<dot]) + String(string[zoneStart...])
        }
        guard let date = try? Date(whole, strategy: .iso8601) else { return nil }
        return date.addingTimeInterval(fraction)
    }

    static let decodingStrategy: JSONDecoder.DateDecodingStrategy = .custom { decoder in
        let container = try decoder.singleValueContainer()
        let string = try container.decode(String.self)
        guard let date = parse(string) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a PSN date: \(string)")
        }
        return date
    }
}

/// An ISO 8601 duration as the game list writes the time played: `PT228H56M33S`, `PT45M`,
/// `P1DT2H`.
public enum PSNDuration {
    public static func parse(_ string: String) -> TimeInterval? {
        guard string.hasPrefix("P") else { return nil }
        var total: TimeInterval = 0
        var number = ""
        var inTime = false
        var sawValue = false
        for character in string.dropFirst() {
            if character == "T" {
                guard number.isEmpty else { return nil }
                inTime = true
                continue
            }
            if character.isNumber || character == "." || character == "," {
                number.append(character == "," ? "." : character)
                continue
            }
            guard let value = Double(number) else { return nil }
            number = ""
            sawValue = true
            switch (character, inTime) {
            case ("W", false): total += value * 7 * 86_400
            case ("D", false): total += value * 86_400
            case ("H", true): total += value * 3_600
            case ("M", true): total += value * 60
            case ("S", true): total += value
            default: return nil
            }
        }
        return number.isEmpty && sawValue ? total : nil
    }
}

extension JSONDecoder {
    static let psn: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = PSNDate.decodingStrategy
        return decoder
    }()
}

/// A picture's address as PSN writes it. Some come as `http://` (avatars), which iOS refuses to
/// load; PSN's picture servers answer the same address over https.
public enum PSNImageURL {
    public static func from(_ string: String?) -> URL? {
        guard let string, !string.isEmpty, var components = URLComponents(string: string) else { return nil }
        if components.scheme?.lowercased() == "http" {
            components.scheme = "https"
        }
        return components.url
    }

    /// PSN's picture servers that resize by `w`: each answers with its next size up, never larger
    /// than the original (image.api: 296, 370, 764, 1440, 1920, 3840 px; psnobj, trophy icons:
    /// 94, 180, 230, 440, the 512 px original). A PS5 trophy's icon in a list is 90 KB at 230 px
    /// in place of its 400 KB original.
    static let resizingHosts: Set<String> = ["image.api.playstation.com", "psnobj.prod.dl.playstation.net"]

    /// The address of the picture's copy for `pixels` on its longest side, where PSN's server
    /// makes one; any other address as it is.
    public static func sized(_ url: URL, pixels: Int) -> URL {
        guard let host = url.host?.lowercased(), resizingHosts.contains(host),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return url }
        var items = (components.queryItems ?? []).filter { $0.name != "w" }
        items.append(URLQueryItem(name: "w", value: String(pixels)))
        components.queryItems = items
        return components.url ?? url
    }
}
