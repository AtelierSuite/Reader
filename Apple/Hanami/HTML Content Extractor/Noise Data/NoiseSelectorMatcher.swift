import Foundation
import SwiftSoup

nonisolated struct NoiseSelectorMatcher: Sendable {

    enum AttributeMatchKind: Sendable {
        case presence
        case equals(String)
        case prefix(String)
        case contains(String)
    }

    struct AttributeRule: Sendable {
        let key: String
        let kind: AttributeMatchKind
    }

    static let shared = NoiseSelectorMatcher(selectors: NoiseData.selectors)

    let tagNames: Set<String>
    let classNames: Set<String>
    let identifiers: Set<String>
    let tagClasses: [String: Set<String>]
    let attributeRulesByKey: [String: [AttributeRule]]
    let complexSelector: String?

    private init(selectors: [String]) {
        var collectedTags: Set<String> = []
        var collectedClasses: Set<String> = []
        var collectedIdentifiers: Set<String> = []
        var collectedTagClasses: [String: Set<String>] = [:]
        var collectedAttributeRules: [String: [AttributeRule]] = [:]
        var collectedComplex: [String] = []

        for rawSelector in selectors {
            let selector = rawSelector.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !selector.isEmpty else { continue }

            if Self.isSimpleToken(selector) {
                collectedTags.insert(selector.lowercased())
            } else if selector.hasPrefix("."), Self.isSimpleToken(selector.dropFirst()) {
                collectedClasses.insert(String(selector.dropFirst()).lowercased())
            } else if selector.hasPrefix("#"), Self.isSimpleToken(selector.dropFirst()) {
                collectedIdentifiers.insert(String(selector.dropFirst()))
            } else if let (tagName, className) = Self.parseTagClass(selector) {
                collectedTagClasses[className, default: []].insert(tagName)
            } else if let rule = Self.parseSingleAttributeSelector(selector) {
                collectedAttributeRules[rule.key, default: []].append(rule)
            } else {
                collectedComplex.append(selector)
            }
        }

        self.tagNames = collectedTags
        self.classNames = collectedClasses
        self.identifiers = collectedIdentifiers
        self.tagClasses = collectedTagClasses
        self.attributeRulesByKey = collectedAttributeRules
        self.complexSelector = collectedComplex.isEmpty ? nil : collectedComplex.joined(separator: ", ")
    }

    func removeMatches(from root: Element) {
        var matchedElements: [Element] = []
        collectMatches(in: root, into: &matchedElements)
        for element in matchedElements {
            try? element.remove()
        }
        if let complexSelector, let remaining = try? root.select(complexSelector) {
            try? remaining.remove()
        }
    }

    private func collectMatches(in container: Element, depth: Int = 0, into matchedElements: inout [Element]) {
        guard depth < HTMLContentExtractor.maxTraversalDepth else { return }
        for child in container.children().array() {
            if matches(child) {
                matchedElements.append(child)
            } else {
                collectMatches(in: child, depth: depth + 1, into: &matchedElements)
            }
        }
    }

    private func matches(_ element: Element) -> Bool {
        let tagName = element.tagName().lowercased()
        if tagNames.contains(tagName) {
            return true
        }
        guard let attributes = element.getAttributes() else { return false }
        for attribute in attributes {
            let key = attribute.getKey().lowercased()
            let value = attribute.getValue()
            if key == "id", identifiers.contains(value) {
                return true
            }
            if key == "class", matchesClassAttribute(value, tagName: tagName) {
                return true
            }
            if let rules = attributeRulesByKey[key], matchesAttributeRules(rules, value: value) {
                return true
            }
        }
        return false
    }

    private func matchesClassAttribute(_ classAttribute: String, tagName: String) -> Bool {
        for rawToken in classAttribute.split(whereSeparator: \.isWhitespace) {
            let loweredToken = rawToken.lowercased()
            if classNames.contains(loweredToken) {
                return true
            }
            if let allowedTags = tagClasses[loweredToken], allowedTags.contains(tagName) {
                return true
            }
        }
        return false
    }

    private func matchesAttributeRules(_ rules: [AttributeRule], value: String) -> Bool {
        var loweredValue: String?
        for rule in rules {
            switch rule.kind {
            case .presence:
                return true
            case .equals(let expected):
                let candidate = loweredValue ?? value.lowercased()
                loweredValue = candidate
                if candidate == expected { return true }
            case .prefix(let expected):
                let candidate = loweredValue ?? value.lowercased()
                loweredValue = candidate
                if candidate.hasPrefix(expected) { return true }
            case .contains(let expected):
                let candidate = loweredValue ?? value.lowercased()
                loweredValue = candidate
                if candidate.contains(expected) { return true }
            }
        }
        return false
    }

    private static func isSimpleToken(_ text: some StringProtocol) -> Bool {
        guard !text.isEmpty else { return false }
        return text.utf8.allSatisfy { byte in
            (byte >= 97 && byte <= 122)
                || (byte >= 65 && byte <= 90)
                || (byte >= 48 && byte <= 57)
                || byte == 45
                || byte == 95
        }
    }

    private static func parseTagClass(_ selector: String) -> (tagName: String, className: String)? {
        let parts = selector.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2,
              isSimpleToken(parts[0]),
              isSimpleToken(parts[1]) else {
            return nil
        }
        return (parts[0].lowercased(), parts[1].lowercased())
    }

    private static func parseSingleAttributeSelector(_ selector: String) -> AttributeRule? {
        guard selector.hasPrefix("["), selector.hasSuffix("]") else { return nil }
        let inner = selector.dropFirst().dropLast()
        guard !inner.contains("["), !inner.contains("]") else { return nil }

        if let operatorRange = inner.range(of: "*=") {
            let key = inner[..<operatorRange.lowerBound]
            let rawValue = inner[operatorRange.upperBound...]
            guard isSimpleToken(key) else { return nil }
            let value = unquoted(rawValue).lowercased()
            return AttributeRule(key: key.lowercased(), kind: .contains(value))
        }
        if let operatorRange = inner.range(of: "^=") {
            let key = inner[..<operatorRange.lowerBound]
            let rawValue = inner[operatorRange.upperBound...]
            guard isSimpleToken(key) else { return nil }
            let value = unquoted(rawValue).lowercased()
            return AttributeRule(key: key.lowercased(), kind: .prefix(value))
        }
        if let equalsIndex = inner.firstIndex(of: "=") {
            let key = inner[..<equalsIndex]
            let rawValue = inner[inner.index(after: equalsIndex)...]
            guard isSimpleToken(key) else { return nil }
            let value = unquoted(rawValue).lowercased()
            return AttributeRule(key: key.lowercased(), kind: .equals(value))
        }
        guard isSimpleToken(inner) else { return nil }
        return AttributeRule(key: inner.lowercased(), kind: .presence)
    }

    private static func unquoted(_ text: Substring) -> Substring {
        if (text.hasPrefix("\"") && text.hasSuffix("\""))
            || (text.hasPrefix("'") && text.hasSuffix("'")),
           text.count >= 2 {
            return text.dropFirst().dropLast()
        }
        return text
    }
}
