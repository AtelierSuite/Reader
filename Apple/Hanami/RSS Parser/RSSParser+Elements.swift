import Foundation

nonisolated extension RSSParser {

    static let maximumMediaImageCount = 10

    func handleStartElement(_ elementName: String, attributes attributeDict: [String: String]) {
        switch elementName {
        case "rss":
            break
        case "feed":
            isAtom = true
        case "image":
            if !isInsideItem { isInsideImage = true }
        case "item", "entry":
            isInsideItem = true
            resetItemState()
        case "link" where isAtom:
            handleAtomLink(attributeDict)
        case "content" where isAtom && isInsideItem:
            let type = attributeDict["type"]
            currentContentIsPlainText = type == nil || type == "text"
        default:
            handleMediaRSSElement(elementName, attributes: attributeDict)
        }
    }

    private func handleMediaRSSElement(_ elementName: String, attributes attributeDict: [String: String]) {
        switch elementName {
        case "media:group":
            mediaGroupDepth += 1
        case "enclosure", "media:content":
            handleMediaElement(elementName, attributes: attributeDict)
        case "media:thumbnail":
            if let url = attributeDict["url"], !isAvatarSizedThumbnail(attributeDict) {
                currentImageURL = url
            }
        default:
            handleITunesElement(elementName, attributes: attributeDict)
        }
    }

    private func handleITunesElement(_ elementName: String, attributes attributeDict: [String: String]) {
        switch elementName {
        case "itunes:type" where !isInsideItem,
             "itunes:author" where !isInsideItem,
             "itunes:owner" where !isInsideItem:
            hasITunesNamespace = true
        case "podcast:transcript" where isInsideItem:
            let candidate = attributeDict["url"].map {
                PublisherTranscriptLink(url: $0, type: attributeDict["type"]?.lowercased() ?? "")
            }
            if let candidate, candidate.format.preference > (currentTranscript?.format.preference ?? 0) {
                currentTranscript = candidate
            }
        case "itunes:image" where isInsideItem:
            if let url = attributeDict["href"], currentImageURL.isEmpty {
                currentImageURL = url
            }
        default:
            break
        }
    }

    func resetItemState() {
        captureStack.removeAll()
        currentTitle = ""
        currentLink = ""
        currentDescription = ""
        mediaDescription = ""
        currentAuthor = ""
        currentContent = ""
        currentDateStrings = [:]
        currentImageURL = ""
        currentMediaImageURLs = []
        mediaGroupDepth = 0
        currentAudioURL = ""
        currentDuration = ""
        currentTranscript = nil
        currentSourceFields = [:]
        currentContentIsPlainText = false
    }

    /// GitHub and similar feeds attach the author's avatar as a 30pt thumbnail, which is not the entry's picture.
    private func isAvatarSizedThumbnail(_ attributes: [String: String]) -> Bool {
        guard let width = attributes["width"].flatMap(Int.init) else { return false }
        return width <= 60
    }

    private func handleAtomLink(_ attributes: [String: String]) {
        let rel = attributes["rel"] ?? "alternate"
        guard let href = attributes["href"] else { return }
        if rel == "enclosure", isInsideItem {
            handleMediaElement("enclosure", attributes: ["url": href, "type": attributes["type"] ?? ""])
            return
        }
        guard rel == "alternate" else { return }
        if isInsideItem {
            currentLink = href
        } else {
            feedLink = href
        }
    }

    private func handleMediaElement(_ elementName: String, attributes: [String: String]) {
        guard let url = attributes["url"], !url.isEmpty else { return }

        let type = attributes["type"]?.lowercased() ?? ""
        if type.hasPrefix("audio/") {
            currentAudioURL = url
            return
        }
        if type.hasPrefix("image/") {
            addMediaImage(url)
            return
        }
        if type.hasPrefix("text/html") {
            currentSourceFields[RSSParser.linkedPageSourceField] = url
            return
        }

        let medium = attributes["medium"]?.lowercased()
        guard medium != "video", medium != "audio", !type.hasPrefix("video/") else { return }
        if medium == "image" {
            addMediaImage(url)
        } else if elementName == "media:content", currentImageURL.isEmpty {
            currentImageURL = url
        } else if elementName == "enclosure", !type.contains("/"), RSSParser.looksLikeImageURL(url) {
            addMediaImage(url)
        }
    }

    /// Zenn sends `type="false"` on its thumbnail enclosure, so a missing or bogus type falls back to the address.
    static func looksLikeImageURL(_ url: String) -> Bool {
        guard let components = URLComponents(string: url) else { return false }
        let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "gif", "webp", "avif", "heic"]
        let pathExtension = (components.path as NSString).pathExtension.lowercased()
        return imageExtensions.contains(pathExtension) || components.path.contains("/image/upload/")
    }

    // `media:group` lists renditions of one image, not separate images.
    private func addMediaImage(_ url: String) {
        guard mediaGroupDepth == 0 else {
            if currentMediaImageURLs.isEmpty { currentImageURL = url }
            return
        }
        guard isLikelyHeroImage(url) else {
            if currentImageURL.isEmpty { currentImageURL = url }
            return
        }
        guard currentMediaImageURLs.count < Self.maximumMediaImageCount,
              !currentMediaImageURLs.contains(url) else { return }
        if currentMediaImageURLs.isEmpty { currentImageURL = url }
        currentMediaImageURLs.append(url)
    }

    func appendCharacters(_ string: String, for elementName: String) {
        if isInsideItem {
            appendItemCharacters(string, for: elementName)
        } else {
            appendFeedCharacters(string, for: elementName)
        }
    }

    private func appendItemCharacters(_ string: String, for elementName: String) {
        switch elementName {
        case "title": currentTitle += string
        case "link": if !isAtom { currentLink += string }
        case "description", "summary", "subtitle": currentDescription += string
        case "media:description": mediaDescription += string
        case "dc:creator", "author", "name": currentAuthor += string
        case "content:encoded", "content": currentContent += string
        // Kept separate per element; feeds like PubMed provide several date elements per item
        case "pubDate", "published", "dc:date", "updated":
            currentDateStrings[elementName, default: ""] += string
        case "itunes:duration": currentDuration += string
        default:
            if RSSParser.sourceFieldElements.contains(elementName) {
                currentSourceFields[elementName, default: ""] += string
            }
        }
    }

    private func appendFeedCharacters(_ string: String, for elementName: String) {
        guard !isInsideImage else { return }
        switch elementName {
        case "title": feedTitle += string
        case "link": if !isAtom { feedLink += string }
        case "description", "subtitle": feedDescription += string
        case "generator": feedGenerator += string
        default: break
        }
    }

    func preferredItemDateString() -> String {
        let elementPriority = ["pubDate", "published", "dc:date", "updated"]
        for elementName in elementPriority {
            guard let value = currentDateStrings[elementName] else { continue }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return ""
    }

    func resolveImageURL() -> String? {
        if !currentImageURL.isEmpty {
            return currentImageURL
        }
        if !currentContent.isEmpty, let url = extractImageFromHTML(currentContent) {
            return url
        }
        if !currentDescription.isEmpty, let url = extractImageFromHTML(currentDescription) {
            return url
        }
        return nil
    }
}
