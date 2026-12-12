import Foundation

public extension InstagramProvider {

    func fetchSinglePost(shortcode: String) async -> ParsedInstagramPost? {
        guard !shortcode.isEmpty,
              let postURL = URL(string: "https://www.instagram.com/p/\(shortcode)/"),
              let cookies = Self.getInstagramCookies() else {
            return nil
        }

        let session = makeSession(cookies: cookies)
        defer {
            Self.persistRotatedCookies(from: session)
            session.finishTasksAndInvalidate()
        }

        let request = buildHTMLRequest(url: postURL)
        let data: Data
        do {
            data = try await Self.performRequest(request, session: session)
        } catch {
            log("InstagramProvider", "Single post fetch error shortcode=\(shortcode): \(error)")
            return nil
        }

        guard let html = String(data: data, encoding: .utf8) else { return nil }
        return Self.parseSinglePostHTML(html, shortcode: shortcode)
    }
}
