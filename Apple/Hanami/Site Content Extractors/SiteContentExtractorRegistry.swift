import Foundation

public nonisolated enum SiteContentExtractorRegistry {

    public static let all: [SiteContentExtractor] = [
        WikipediaExtractor(),
        GitHubExtractor(),
        StackOverflowExtractor(),
        VergeExtractor(),
        ZennExtractor(),
        QiitaExtractor(),
        MothershipExtractor(),
        TomsHardwareExtractor(),
        France24Extractor(),
        AppleExtractor(),
        ZDNETExtractor(),
        NineToFiveExtractor(),
        SlashdotExtractor(),
        TechCrunchExtractor(),
        SubstackExtractor()
    ]

    public static func extractor(for url: URL) -> SiteContentExtractor? {
        all.first { $0.canHandle(url: url) }
    }
}
