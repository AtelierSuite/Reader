import Foundation
import SwiftSoup

/// Site-specific override invoked before the generic extractor.
public nonisolated protocol SiteContentExtractor: Sendable {
    func canHandle(url: URL) -> Bool

    /// Set to true when the site requires WebView-based fetching because
    /// content is dynamically loaded. Generic HTTP fetch is bypassed and
    /// the WebView-rendered HTML is fed to the standard text extractor.
    var requiresWebView: Bool { get }

    /// True when the mobile user agent redirects to a JS-only shell and the desktop page should be fetched instead.
    var prefersDesktopUserAgent: Bool { get }

    /// True when a feed's own content for this page is complete, so it is shown instead of fetching the page.
    func prefersFeedContent(for url: URL) -> Bool

    /// Returns extracted content, or nil to fall back to the generic pipeline.
    func extract(
        document: Document,
        baseURL: URL,
        excludeTitle: String?
    ) -> ExtractionResult?
}

public nonisolated extension SiteContentExtractor {
    var requiresWebView: Bool { false }

    var prefersDesktopUserAgent: Bool { false }

    func prefersFeedContent(for _: URL) -> Bool { false }

    func matchesHost(_ url: URL, _ domains: [String]) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return domains.contains { host == $0 || host.hasSuffix(".\($0)") }
    }
}
