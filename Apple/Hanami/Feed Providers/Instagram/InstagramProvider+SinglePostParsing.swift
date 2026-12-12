import Foundation

public extension InstagramProvider {

    static func parseSinglePostHTML(_ html: String, shortcode: String) -> ParsedInstagramPost? {
        for scriptBody in applicationJSONScripts(in: html) {
            if scriptBody.contains("xdt_api__v1__media__shortcode__web_info"),
               let post = parseWebInfoScript(scriptBody) {
                return post
            }
            if scriptBody.contains("xdt_shortcode_media"),
               let post = parseShortcodeMediaScript(scriptBody, fallbackShortcode: shortcode) {
                return post
            }
        }
        return nil
    }

    private static func applicationJSONScripts(in html: String) -> [String] {
        let pattern = #"<script[^>]*type=\"application/json\"[^>]*>([\s\S]*?)</script>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return []
        }
        let nsHTML = html as NSString
        let matches = regex.matches(
            in: html, range: NSRange(location: 0, length: nsHTML.length)
        )
        return matches.compactMap { match in
            guard match.numberOfRanges >= 2 else { return nil }
            return nsHTML.substring(with: match.range(at: 1))
        }
    }

    private static func parseWebInfoScript(_ payload: String) -> ParsedInstagramPost? {
        guard let data = payload.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data),
              let item = findWebInfoItem(in: json),
              let user = item["user"] as? [String: Any],
              let username = user["username"] as? String,
              !username.isEmpty else {
            return nil
        }
        return parseV1Item(
            item: item,
            username: username,
            displayName: user["full_name"] as? String
        )
    }

    private static func findWebInfoItem(in object: Any) -> [String: Any]? {
        if let dictionary = object as? [String: Any] {
            if let webInfo = dictionary["xdt_api__v1__media__shortcode__web_info"] as? [String: Any],
               let items = webInfo["items"] as? [[String: Any]],
               let firstItem = items.first {
                return firstItem
            }
            for value in dictionary.values {
                if let found = findWebInfoItem(in: value) { return found }
            }
        } else if let array = object as? [Any] {
            for value in array {
                if let found = findWebInfoItem(in: value) { return found }
            }
        }
        return nil
    }

    private static func parseShortcodeMediaScript(
        _ payload: String,
        fallbackShortcode: String
    ) -> ParsedInstagramPost? {
        guard let data = payload.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data),
              let media = findShortcodeMedia(in: json),
              let owner = media["owner"] as? [String: Any],
              let username = owner["username"] as? String,
              !username.isEmpty else {
            return nil
        }

        let identifier = (media["id"] as? String) ?? fallbackShortcode
        let code = (media["shortcode"] as? String) ?? fallbackShortcode
        let fullName = owner["full_name"] as? String
        let authorName = (fullName?.isEmpty == false) ? fullName! : username

        let captionText = extractShortcodeCaption(from: media)
        let (imageURL, carouselImageURLs) = extractShortcodeImages(from: media)

        var publishedDate: Date?
        if let timestamp = media["taken_at_timestamp"] as? TimeInterval {
            publishedDate = Date(timeIntervalSince1970: timestamp)
        } else if let timestampInt = media["taken_at_timestamp"] as? Int {
            publishedDate = Date(timeIntervalSince1970: TimeInterval(timestampInt))
        }

        let isReel = (media["product_type"] as? String) == "clips"
        let pathSegment = isReel ? "reel" : "p"
        let postURL = "https://www.instagram.com/\(pathSegment)/\(code)/"

        return ParsedInstagramPost(
            id: identifier,
            text: captionText,
            author: authorName,
            authorHandle: username,
            url: postURL,
            imageURL: imageURL,
            carouselImageURLs: carouselImageURLs,
            publishedDate: publishedDate
        )
    }

    private static func findShortcodeMedia(in object: Any) -> [String: Any]? {
        if let dictionary = object as? [String: Any] {
            if let media = dictionary["xdt_shortcode_media"] as? [String: Any] {
                return media
            }
            for value in dictionary.values {
                if let found = findShortcodeMedia(in: value) { return found }
            }
        } else if let array = object as? [Any] {
            for value in array {
                if let found = findShortcodeMedia(in: value) { return found }
            }
        }
        return nil
    }

    private static func extractShortcodeCaption(from media: [String: Any]) -> String {
        if let captionContainer = media["edge_media_to_caption"] as? [String: Any],
           let edges = captionContainer["edges"] as? [[String: Any]],
           let firstNode = edges.first?["node"] as? [String: Any],
           let text = firstNode["text"] as? String {
            return text
        }
        return ""
    }

    private static func extractShortcodeImages(
        from media: [String: Any]
    ) -> (imageURL: String?, carouselImageURLs: [String]) {
        var carouselImageURLs: [String] = []
        if let sidecar = media["edge_sidecar_to_children"] as? [String: Any],
           let edges = sidecar["edges"] as? [[String: Any]] {
            for edge in edges {
                if let node = edge["node"] as? [String: Any],
                   let displayURL = node["display_url"] as? String {
                    carouselImageURLs.append(displayURL)
                }
            }
        }
        let primaryImageURL = carouselImageURLs.first
            ?? (media["display_url"] as? String)
            ?? (media["thumbnail_src"] as? String)
        return (primaryImageURL, carouselImageURLs)
    }
}
