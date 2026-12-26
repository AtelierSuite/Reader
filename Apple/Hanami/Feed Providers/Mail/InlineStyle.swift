import Foundation
import SwiftSoup

nonisolated struct InlineStyle {

    private let declarations: [String: String]

    init(of element: Element) {
        let style = ((try? element.attr("style")) ?? "").lowercased()
        var declarations: [String: String] = [:]
        for declaration in style.split(separator: ";") {
            let parts = declaration.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let property = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
            declarations[property] = parts[1]
                .replacingOccurrences(of: "!important", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        self.declarations = declarations
    }

    var isHidden: Bool {
        declarations["display"] == "none"
            || declarations["visibility"] == "hidden"
            || declarations["mso-hide"] == "all"
            || number("opacity") == 0
            || number("max-height") == 0
    }

    var hasZeroFontSize: Bool { number("font-size") == 0 }

    var hasVisibleFontSize: Bool {
        guard let size = declarations["font-size"] else { return false }
        return size != "inherit" && !hasZeroFontSize
    }

    var isPixelSized: Bool {
        ["width", "height"].contains { property in
            guard let value = declarations[property], value == "0" || value.hasSuffix("px"),
                  let size = number(property) else { return false }
            return size <= 1
        }
    }

    private func number(_ property: String) -> Double? {
        guard let value = declarations[property] else { return nil }
        return Double(value.prefix { $0.isNumber || $0 == "." })
    }
}
