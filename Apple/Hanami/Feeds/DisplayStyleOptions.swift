import Foundation

/// Layout choices for one display style, shared by every page that uses it.
public nonisolated struct DisplayStyleOptions: Equatable, Sendable {

    public static let titleLineChoices = 1...5

    public var titleLines: Int?

    public init(titleLines: Int? = nil) {
        self.titleLines = titleLines
    }

    public static func storageKey(for style: FeedDisplayStyle) -> String {
        "Display.StyleOptions.\(style.optionsStyle.rawValue)"
    }

    public static func stored(
        for style: FeedDisplayStyle, in defaults: UserDefaults = .standard
    ) -> DisplayStyleOptions {
        defaults.string(forKey: storageKey(for: style)).flatMap(DisplayStyleOptions.init(rawValue:))
            ?? DisplayStyleOptions()
    }

    public func save(for style: FeedDisplayStyle, in defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.storageKey(for: style))
    }

    /// The lines a title may take, or nil for a style whose titles aren't adjustable.
    public func resolvedTitleLines(for style: FeedDisplayStyle) -> Int? {
        guard let defaultTitleLines = style.defaultTitleLines else { return nil }
        return titleLines ?? defaultTitleLines
    }

    /// Choosing the style's own default clears the choice, so the style keeps its special cases.
    public mutating func setTitleLines(_ lines: Int, for style: FeedDisplayStyle) {
        titleLines = lines == style.defaultTitleLines ? nil : lines
    }
}

nonisolated extension DisplayStyleOptions: RawRepresentable {

    private struct Payload: Codable {
        var titleLines: Int?
    }

    public init?(rawValue: String) {
        guard let payload = try? JSONDecoder().decode(Payload.self, from: Data(rawValue.utf8)) else { return nil }
        titleLines = payload.titleLines.map {
            min(max($0, Self.titleLineChoices.lowerBound), Self.titleLineChoices.upperBound)
        }
    }

    public var rawValue: String {
        let data = (try? JSONEncoder().encode(Payload(titleLines: titleLines))) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }
}

public nonisolated extension FeedDisplayStyle {

    /// The Feed variants share one row, so they share one set of options.
    var optionsStyle: FeedDisplayStyle {
        switch self {
        case .feedSingle, .feedGrid: .feed
        default: self
        }
    }

    var defaultTitleLines: Int? {
        switch optionsStyle {
        case .inbox:
            #if os(macOS)
            3
            #else
            1
            #endif
        case .compact:
            #if os(macOS)
            1
            #else
            3
            #endif
        case .timeline: 2
        case .feed: 3
        default: nil
        }
    }
}
