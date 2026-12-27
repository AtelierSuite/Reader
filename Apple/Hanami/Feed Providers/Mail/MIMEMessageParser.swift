import Foundation

public nonisolated struct ParsedEmailAddress: Equatable, Sendable {
    public let name: String?
    public let address: String

    public init(name: String?, address: String) {
        self.name = name
        self.address = address.lowercased()
    }
}

public nonisolated struct ParsedMIMEMessage: Sendable {
    public let messageID: String?
    public let subject: String
    public let from: ParsedEmailAddress?
    public let date: Date?
    public let listID: String?
    public let listName: String?
    public let listUnsubscribe: String?
    public let htmlBody: String?
    public let plainTextBody: String?

    public var isLikelyNewsletter: Bool {
        listID != nil || listUnsubscribe != nil
    }
}

/// Pure-Swift RFC 5322 & MIME parser supporting multipart trees, base64, quoted-printable,
/// RFC 2047 encoded headers, and charsets including ISO-2022-JP for Japanese newsletters.
public nonisolated enum MIMEMessageParser {

    public static func parse(rawData: Data) -> ParsedMIMEMessage {
        let (headerData, bodyData) = splitHeadersAndBody(rawData)
        let headers = parseHeaders(headerData)

        let rawSubject = headers["subject"] ?? ""
        let subject = decodeEncodedWords(rawSubject).trimmingCharacters(in: .whitespacesAndNewlines)
        let from = headers["from"].flatMap(parseAddress)
        let date = headers["date"].flatMap(parseRFC2822Date)
        let messageID = headers["message-id"].flatMap(extractAngleBracketValue)
        let (listID, listName) = headers["list-id"].map(parseListID) ?? (nil, nil)
        let listUnsubscribe = headers["list-unsubscribe"]?.trimmingCharacters(in: .whitespacesAndNewlines)

        var htmlBody: String?
        var plainTextBody: String?
        if !bodyData.isEmpty {
            extractBodies(
                headers: headers,
                bodyData: bodyData,
                htmlBody: &htmlBody,
                plainTextBody: &plainTextBody,
                depth: 0
            )
        }

        return ParsedMIMEMessage(
            messageID: messageID,
            subject: subject,
            from: from,
            date: date,
            listID: listID,
            listName: listName,
            listUnsubscribe: listUnsubscribe?.isEmpty == true ? nil : listUnsubscribe,
            htmlBody: htmlBody,
            plainTextBody: plainTextBody
        )
    }

    // MARK: - Header Splitting & Unfolding

    static func splitHeadersAndBody(_ data: Data) -> (headers: Data, body: Data) {
        let crlfcrlf = Data([0x0D, 0x0A, 0x0D, 0x0A])
        let lflf = Data([0x0A, 0x0A])
        if let range = data.range(of: crlfcrlf) {
            return (data.subdata(in: 0..<range.lowerBound), data.subdata(in: range.upperBound..<data.count))
        }
        if let range = data.range(of: lflf) {
            return (data.subdata(in: 0..<range.lowerBound), data.subdata(in: range.upperBound..<data.count))
        }
        return (data, Data())
    }

    static func parseHeaders(_ headerData: Data) -> [String: String] {
        let text = String(data: headerData, encoding: .utf8)
            ?? String(data: headerData, encoding: .isoLatin1)
            ?? ""
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        var unfoldedLines: [String] = []
        for line in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            let lineString = String(line)
            if (lineString.hasPrefix(" ") || lineString.hasPrefix("\t")), !unfoldedLines.isEmpty {
                unfoldedLines[unfoldedLines.count - 1] += " " + lineString.trimmingCharacters(in: .whitespaces)
            } else if !lineString.isEmpty {
                unfoldedLines.append(lineString)
            }
        }
        var headers: [String: String] = [:]
        for line in unfoldedLines {
            guard let colonIndex = line.firstIndex(of: ":") else { continue }
            let key = line[..<colonIndex].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colonIndex)...].trimmingCharacters(in: .whitespaces)
            if headers[key] == nil {
                headers[key] = value
            }
        }
        return headers
    }

    // MARK: - Body Extraction

    private static func extractBodies(
        headers: [String: String],
        bodyData: Data,
        htmlBody: inout String?,
        plainTextBody: inout String?,
        depth: Int
    ) {
        guard depth < 12 else { return }
        let contentTypeHeader = headers["content-type"] ?? "text/plain; charset=utf-8"
        let (mediaType, parameters) = parseContentType(contentTypeHeader)

        if mediaType.hasPrefix("multipart/"), let boundary = parameters["boundary"], !boundary.isEmpty {
            let parts = splitMultipartBody(bodyData, boundary: boundary)
            for partData in parts {
                let (partHeaderData, partBodyData) = splitHeadersAndBody(partData)
                let partHeaders = parseHeaders(partHeaderData)
                let disposition = (partHeaders["content-disposition"] ?? "").lowercased()
                if disposition.hasPrefix("attachment") { continue }
                extractBodies(
                    headers: partHeaders,
                    bodyData: partBodyData,
                    htmlBody: &htmlBody,
                    plainTextBody: &plainTextBody,
                    depth: depth + 1
                )
            }
            return
        }

        let transferEncoding = (headers["content-transfer-encoding"] ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let decodedBytes = decodeTransferEncoding(bodyData, encoding: transferEncoding)
        let charset = parameters["charset"] ?? "utf-8"
        guard let decodedText = decodeString(decodedBytes, charset: charset) else { return }

        if mediaType == "text/html" {
            if htmlBody == nil || decodedText.count > (htmlBody?.count ?? 0) {
                htmlBody = decodedText
            }
        } else if mediaType == "text/plain" {
            if plainTextBody == nil || decodedText.count > (plainTextBody?.count ?? 0) {
                plainTextBody = decodedText
            }
        }
    }

    static func parseContentType(_ raw: String) -> (mediaType: String, parameters: [String: String]) {
        let segments = raw.split(separator: ";").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let mediaType = (segments.first ?? "text/plain").lowercased()
        var parameters: [String: String] = [:]
        for segment in segments.dropFirst() {
            guard let equals = segment.firstIndex(of: "=") else { continue }
            let key = segment[..<equals].trimmingCharacters(in: .whitespaces).lowercased()
            var value = segment[segment.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 {
                value = String(value.dropFirst().dropLast())
            }
            parameters[key] = value
        }
        return (mediaType, parameters)
    }

    static func splitMultipartBody(_ bodyData: Data, boundary: String) -> [Data] {
        let delimiter = Data("--\(boundary)".utf8)
        var parts: [Data] = []
        var searchStart = 0

        var boundaryLocations: [Range<Data.Index>] = []
        while searchStart < bodyData.count,
              let range = bodyData.range(of: delimiter, in: searchStart..<bodyData.count) {
            boundaryLocations.append(range)
            searchStart = range.upperBound
        }

        for index in 0..<boundaryLocations.count {
            let afterDelimiter = boundaryLocations[index].upperBound
            if afterDelimiter + 1 < bodyData.count,
               bodyData[afterDelimiter] == 0x2D,
               bodyData[afterDelimiter + 1] == 0x2D {
                break
            }
            guard index + 1 < boundaryLocations.count else { break }
            var partStart = afterDelimiter
            if partStart + 1 < bodyData.count && bodyData[partStart] == 0x0D && bodyData[partStart + 1] == 0x0A {
                partStart += 2
            } else if partStart < bodyData.count && bodyData[partStart] == 0x0A {
                partStart += 1
            }
            var partEnd = boundaryLocations[index + 1].lowerBound
            if partEnd >= 2 && bodyData[partEnd - 2] == 0x0D && bodyData[partEnd - 1] == 0x0A {
                partEnd -= 2
            } else if partEnd >= 1 && bodyData[partEnd - 1] == 0x0A {
                partEnd -= 1
            }
            if partStart < partEnd {
                parts.append(bodyData.subdata(in: partStart..<partEnd))
            }
        }
        return parts
    }

    // MARK: - Transfer Encodings

    static func decodeTransferEncoding(_ data: Data, encoding: String) -> Data {
        switch encoding {
        case "base64":
            let cleaned = String(data: data, encoding: .ascii)?
                .components(separatedBy: .whitespacesAndNewlines)
                .joined() ?? ""
            return Data(base64Encoded: cleaned, options: .ignoreUnknownCharacters) ?? data
        case "quoted-printable":
            return decodeQuotedPrintable(data, headerMode: false)
        default:
            return data
        }
    }

    static func decodeQuotedPrintable(_ data: Data, headerMode: Bool) -> Data {
        let bytes = [UInt8](data)
        var output: [UInt8] = []
        output.reserveCapacity(bytes.count)
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            if headerMode && byte == 0x5F { // '_' -> space in RFC 2047 Q-encoding
                output.append(0x20)
                index += 1
                continue
            }
            if byte == 0x3D { // '='
                if index + 2 < bytes.count && bytes[index + 1] == 0x0D && bytes[index + 2] == 0x0A {
                    index += 3
                    continue
                }
                if index + 1 < bytes.count && bytes[index + 1] == 0x0A {
                    index += 2
                    continue
                }
                if index + 2 < bytes.count,
                   let high = hexValue(bytes[index + 1]),
                   let low = hexValue(bytes[index + 2]) {
                    output.append((high << 4) | low)
                    index += 3
                    continue
                }
            }
            output.append(byte)
            index += 1
        }
        return Data(output)
    }

    private static func hexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
        case 0x30...0x39: byte - 0x30
        case 0x41...0x46: byte - 0x41 + 10
        case 0x61...0x66: byte - 0x61 + 10
        default: nil
        }
    }

    // MARK: - RFC 2047 Encoded Words & Charsets

    private static let encodedWordRegex = try? NSRegularExpression(
        pattern: #"=\?([^?\s]+)\?([BbQq])\?([^?\s]*)\?="#
    )

    public static func decodeEncodedWords(_ raw: String) -> String {
        guard raw.contains("=?"), let regex = encodedWordRegex else { return raw }
        let nsRaw = raw as NSString
        let matches = regex.matches(in: raw, range: NSRange(location: 0, length: nsRaw.length))
        guard !matches.isEmpty else { return raw }

        var output = ""
        var lastEnd = 0
        var previousWasEncodedWord = false

        for match in matches {
            if match.range.location > lastEnd {
                let between = nsRaw.substring(with: NSRange(location: lastEnd, length: match.range.location - lastEnd))
                let onlyWhitespace = between.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                if !(previousWasEncodedWord && onlyWhitespace) {
                    output += between
                }
            }
            let charset = nsRaw.substring(with: match.range(at: 1))
            let encoding = nsRaw.substring(with: match.range(at: 2)).uppercased()
            let payload = nsRaw.substring(with: match.range(at: 3))

            let decodedData: Data?
            if encoding == "B" {
                decodedData = Data(base64Encoded: payload, options: .ignoreUnknownCharacters)
            } else {
                decodedData = decodeQuotedPrintable(Data(payload.utf8), headerMode: true)
            }

            if let decodedData, let decodedString = decodeString(decodedData, charset: charset) {
                output += decodedString
                previousWasEncodedWord = true
            } else {
                output += nsRaw.substring(with: match.range)
                previousWasEncodedWord = false
            }
            lastEnd = match.range.location + match.range.length
        }

        if lastEnd < nsRaw.length {
            output += nsRaw.substring(from: lastEnd)
        }
        return output
    }

    private static func decodeJapanese(_ data: Data, iso2022: Bool) -> String? {
        let encoding: String.Encoding = iso2022 ? .iso2022JP : .japaneseEUC
        guard data.contains(iso2022 ? 0x2D : 0xAD) else { return String(data: data, encoding: encoding) }
        let bytes = Array(data)
        var doubleByte = !iso2022
        var start = 0
        var index = 0
        var result = ""
        func decodeChunk(to end: Int) -> String? {
            var chunk = iso2022 && start > 0 ? Data([0x1B, 0x24, 0x42]) : Data()
            chunk.append(contentsOf: bytes[start..<end])
            if iso2022 && end < bytes.count { chunk.append(contentsOf: [0x1B, 0x28, 0x42]) }
            return String(data: chunk, encoding: encoding)
        }
        while index + 1 < bytes.count {
            if iso2022, bytes[index] == 0x1B, index + 2 < bytes.count {
                doubleByte = bytes[index + 1] == 0x24 && [0x40, 0x42].contains(bytes[index + 2])
                index += 3
                continue
            }
            guard doubleByte, iso2022 ? bytes[index] >= 0x21 : bytes[index] >= 0x80 else {
                index += 1
                continue
            }
            let column = Int(bytes[index + 1]) - (iso2022 ? 0x21 : 0xA1)
            if bytes[index] == (iso2022 ? 0x2D : 0xAD), (0..<20).contains(column) {
                guard let prefix = decodeChunk(to: index),
                      let symbol = UnicodeScalar(0x2460 + column) else { return nil }
                result += prefix + String(symbol)
                start = index + 2
            }
            index += !iso2022 && bytes[index] == 0x8F ? 3 : 2
        }
        guard let suffix = decodeChunk(to: bytes.count) else { return nil }
        return result + suffix
    }

    public static func decodeString(_ data: Data, charset rawCharset: String) -> String? {
        let charset = rawCharset.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "_", with: "-")

        switch charset {
        case "utf-8", "utf8", "us-ascii", "ascii":
            return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
        case "iso-2022-jp", "csiso2022jp", "iso-2022-jp-1", "iso-2022-jp-2":
            if let decoded = decodeJapanese(data, iso2022: true) {
                return decoded
            }
            return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
        case "shift-jis", "shift_jis", "sjis", "cp932", "ms932", "windows-31j":
            return String(data: data, encoding: .shiftJIS)
                ?? String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: .isoLatin1)
        case "euc-jp", "eucjp":
            return decodeJapanese(data, iso2022: false)
                ?? String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: .isoLatin1)
        case "iso-8859-1", "latin1", "latin-1":
            return String(data: data, encoding: .isoLatin1)
        case "windows-1252", "cp1252":
            return String(data: data, encoding: .windowsCP1252) ?? String(data: data, encoding: .isoLatin1)
        case "utf-16", "utf16":
            return String(data: data, encoding: .utf16)
        case "utf-16be":
            return String(data: data, encoding: .utf16BigEndian)
        case "utf-16le":
            return String(data: data, encoding: .utf16LittleEndian)
        default:
            #if canImport(CoreFoundation)
            let cfEncoding = CFStringConvertIANACharSetNameToEncoding(charset as CFString)
            if cfEncoding != kCFStringEncodingInvalidId {
                let nsEncoding = CFStringConvertEncodingToNSStringEncoding(cfEncoding)
                if let decoded = String(data: data, encoding: String.Encoding(rawValue: nsEncoding)) {
                    return decoded
                }
            }
            #endif
            return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
        }
    }

    // MARK: - Address, List-Id, and Date Parsing

    public static func parseAddress(_ raw: String) -> ParsedEmailAddress? {
        let decoded = decodeEncodedWords(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !decoded.isEmpty else { return nil }
        if let open = decoded.lastIndex(of: "<"), let close = decoded.lastIndex(of: ">"), open < close {
            let address = String(decoded[decoded.index(after: open)..<close])
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            guard address.contains("@") else { return nil }
            var displayName = String(decoded[..<open]).trimmingCharacters(in: .whitespacesAndNewlines)
            if displayName.hasPrefix("\""), displayName.hasSuffix("\""), displayName.count >= 2 {
                displayName = String(displayName.dropFirst().dropLast())
            }
            displayName = displayName.replacingOccurrences(of: "\\\"", with: "\"")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return ParsedEmailAddress(name: displayName.isEmpty ? nil : displayName, address: address)
        }
        let cleaned = decoded.trimmingCharacters(in: CharacterSet(charactersIn: "<>\" "))
        guard cleaned.contains("@") else { return nil }
        return ParsedEmailAddress(name: nil, address: cleaned)
    }

    public static func parseListID(_ raw: String) -> (id: String?, name: String?) {
        let decoded = decodeEncodedWords(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !decoded.isEmpty else { return (nil, nil) }
        if let open = decoded.lastIndex(of: "<"), let close = decoded.lastIndex(of: ">"), open < close {
            let identifier = String(decoded[decoded.index(after: open)..<close])
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            var label = String(decoded[..<open]).trimmingCharacters(in: .whitespacesAndNewlines)
            if label.hasPrefix("\""), label.hasSuffix("\""), label.count >= 2 {
                label = String(label.dropFirst().dropLast())
            }
            return (identifier.isEmpty ? nil : identifier, label.isEmpty ? nil : label)
        }
        let lowered = decoded.lowercased()
        return (lowered, nil)
    }

    private static func extractAngleBracketValue(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let open = trimmed.firstIndex(of: "<"), let close = trimmed.lastIndex(of: ">"), open < close {
            let inner = String(trimmed[trimmed.index(after: open)..<close]).trimmingCharacters(in: .whitespaces)
            return inner.isEmpty ? nil : inner
        }
        return trimmed.isEmpty ? nil : trimmed
    }

    private static let dateFormats = [
        "EEE, d MMM yyyy HH:mm:ss Z",
        "EEE, dd MMM yyyy HH:mm:ss Z",
        "d MMM yyyy HH:mm:ss Z",
        "EEE, d MMM yyyy HH:mm:ss zzz",
        "d MMM yyyy HH:mm:ss zzz",
        "EEE, d MMM yyyy HH:mm Z"
    ]

    public static func parseRFC2822Date(_ raw: String) -> Date? {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let parenRange = cleaned.range(of: #"\s*\([^)]*\)$"#, options: .regularExpression) {
            cleaned.removeSubrange(parenRange)
        }
        cleaned = cleaned.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in dateFormats {
            formatter.dateFormat = format
            if let date = formatter.date(from: cleaned) {
                return date
            }
        }
        return nil
    }
}
