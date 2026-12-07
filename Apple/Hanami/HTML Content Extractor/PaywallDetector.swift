import Foundation

/// Detects paywalled articles so the UI can prompt for Safari instead of caching a teaser.
public nonisolated enum PaywallDetector {

    public static let textPatterns: [String] = [
        "subscribe to continue",
        "subscribe to keep reading",
        "subscribe now to continue",
        "this article is for subscribers",
        "this story is for subscribers",
        "already a subscriber",
        "already have an account",
        "register to keep reading",
        "register to continue reading",
        "please sign in to continue",
        "please sign in to read",
        "sign in to continue reading",
        "create a free account to continue",
        "log in to read the rest",
        "unlock this article",
        "unlock unlimited access",
        "become a subscriber to read",
        "you've reached your article limit",
        "this content is reserved"
    ]

    /// True when the HTTP response status or extracted text matches paywall signals.
    public static func detect(
        response: URLResponse?,
        extractedText: String?
    ) -> Bool {
        if let http = response as? HTTPURLResponse,
           (401...403).contains(http.statusCode) {
            return true
        }
        guard let extractedText else { return false }
        let lowered = (extractedText.prefix(2000) + "\n" + extractedText.suffix(2000)).lowercased()
        return textPatterns.contains(where: lowered.contains)
    }

    private static let lowercasedHTMLMarkers: [[UInt8]] = [
        "meta name=\"articleaccess\" content=\"subscriber",
        "<meta property=\"article:content_tier\" content=\"locked",
        "data-testid=\"paywall\"",
        "id=\"paywall\"",
        "data-paywall="
    ].map { Array($0.utf8) }

    @concurrent public static func htmlSuggestsPaywallOffMainActor(_ html: String) async -> Bool {
        htmlSuggestsPaywall(html)
    }

    public static func htmlSuggestsPaywall(_ html: String) -> Bool {
        var htmlCopy = html
        return htmlCopy.withUTF8 { bytes in
            guard !bytes.isEmpty else { return false }
            for startIndex in bytes.indices {
                let firstByte = asciiLowercased(bytes[startIndex])
                for marker in lowercasedHTMLMarkers
                where marker[0] == firstByte && startIndex + marker.count <= bytes.count {
                    var offset = 1
                    while offset < marker.count,
                          asciiLowercased(bytes[startIndex + offset]) == marker[offset] {
                        offset += 1
                    }
                    if offset == marker.count {
                        return true
                    }
                }
            }
            return false
        }
    }

    private static func asciiLowercased(_ byte: UInt8) -> UInt8 {
        (byte >= 65 && byte <= 90) ? byte + 32 : byte
    }
}
