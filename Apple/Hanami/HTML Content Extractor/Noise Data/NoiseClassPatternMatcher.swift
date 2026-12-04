import Foundation
import SwiftSoup

nonisolated struct NoiseClassPatternMatcher: Sendable {

    static let global = NoiseClassPatternMatcher(
        patterns: NoiseData.classPatterns,
        excludedPatterns: []
    )

    static let local = NoiseClassPatternMatcher(
        patterns: NoiseData.classPatterns,
        excludedPatterns: NoiseData.unsafeInsideArticle
    )

    private static let suffixes = ["", "s", "es", "ed", "ing", "ation", "ations"]

    private let patternsBySegmentCount: [Int: Set<String>]
    private let maxSegmentCount: Int

    private init(patterns: [String], excludedPatterns: Set<String>) {
        var grouped: [Int: Set<String>] = [:]
        var maximumLength = 0

        for pattern in patterns where !excludedPatterns.contains(pattern) {
            let normalized = pattern.replacingOccurrences(of: "_", with: "-").lowercased()
            let segmentCount = normalized.split(separator: "-", omittingEmptySubsequences: false).count
            guard segmentCount > 0 else { continue }
            maximumLength = max(maximumLength, segmentCount)
            for suffix in Self.suffixes {
                grouped[segmentCount, default: []].insert(normalized + suffix)
            }
        }

        self.patternsBySegmentCount = grouped
        self.maxSegmentCount = maximumLength
    }

    func matches(_ element: Element) -> Bool {
        let classAttribute = (try? element.attr("class")) ?? ""
        let identifierAttribute = (try? element.attr("id")) ?? ""
        if !classAttribute.isEmpty, matchesRawTokenList(classAttribute) {
            return true
        }
        if !identifierAttribute.isEmpty, matchesRawTokenList(identifierAttribute) {
            return true
        }
        return false
    }

    private func matchesRawTokenList(_ rawList: String) -> Bool {
        for rawToken in rawList.split(whereSeparator: \.isWhitespace) {
            let normalized = Self.normalizeToken(rawToken)
            if matchesNormalizedName(normalized) {
                return true
            }
        }
        return false
    }

    private func matchesNormalizedName(_ name: String) -> Bool {
        guard maxSegmentCount > 0, !name.isEmpty else { return false }
        let segments = name.split(separator: "-", omittingEmptySubsequences: false)
        let segmentCount = segments.count
        let upperLength = min(segmentCount, maxSegmentCount)

        if let singlePatterns = patternsBySegmentCount[1] {
            for segment in segments where singlePatterns.contains(String(segment)) {
                return true
            }
        }

        guard upperLength >= 2 else { return false }
        for length in 2...upperLength {
            guard let patterns = patternsBySegmentCount[length] else { continue }
            for startIndex in 0...(segmentCount - length) {
                let candidate = segments[startIndex..<(startIndex + length)].joined(separator: "-")
                if patterns.contains(candidate) {
                    return true
                }
            }
        }
        return false
    }

    private static func normalizeToken(_ rawToken: Substring) -> String {
        var normalized = ""
        normalized.reserveCapacity(rawToken.utf8.count + 4)
        var previous: Character?
        for character in rawToken {
            if character.isUppercase, let previous, previous.isLowercase {
                normalized.append("-")
            }
            normalized.append(character == "_" ? "-" : character)
            previous = character
        }
        return normalized.lowercased()
    }
}
