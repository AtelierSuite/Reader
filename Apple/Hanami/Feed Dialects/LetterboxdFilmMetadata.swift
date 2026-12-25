import Foundation

public nonisolated struct LetterboxdFilmMetadata: Codable, Hashable, Sendable {
    public var filmTitle: String?
    public var filmYear: String?
    public var memberRating: Double?
    public var memberLike: Bool
    public var rewatch: Bool
    public var watchedDate: String?

    public init(
        filmTitle: String? = nil,
        filmYear: String? = nil,
        memberRating: Double? = nil,
        memberLike: Bool = false,
        rewatch: Bool = false,
        watchedDate: String? = nil
    ) {
        self.filmTitle = filmTitle
        self.filmYear = filmYear
        self.memberRating = memberRating
        self.memberLike = memberLike
        self.rewatch = rewatch
        self.watchedDate = watchedDate
    }

    public var formattedStars: String? {
        guard let memberRating, memberRating > 0 else { return nil }
        let clamped = min(max(memberRating, 0), 5)
        let fullStars = Int(clamped)
        let hasHalfStar = (clamped - Double(fullStars)) >= 0.4
        let stars = String(repeating: "★", count: fullStars) + (hasHalfStar ? "½" : "")
        return stars.isEmpty ? nil : stars
    }

    public var formattedBadges: String? {
        var parts: [String] = []
        if let stars = formattedStars { parts.append(stars) }
        if memberLike { parts.append("♥") }
        if rewatch { parts.append("↻") }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    public var formattedWatchedDate: String? {
        guard let watchedDate, !watchedDate.isEmpty else { return nil }
        let components = watchedDate.split(separator: "-").compactMap { Int($0) }
        guard components.count == 3 else { return watchedDate }
        var dateComponents = DateComponents()
        dateComponents.year = components[0]
        dateComponents.month = components[1]
        dateComponents.day = components[2]
        guard let parsedDate = Calendar(identifier: .gregorian).date(from: dateComponents) else {
            return watchedDate
        }
        return parsedDate.formatted(.dateTime.year().month(.abbreviated).day())
    }

    public func encodedJSON() -> String? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public static func decoded(from jsonString: String?) -> LetterboxdFilmMetadata? {
        guard let jsonString, let data = jsonString.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(LetterboxdFilmMetadata.self, from: data)
    }
}
