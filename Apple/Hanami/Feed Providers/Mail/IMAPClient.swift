import Foundation
#if canImport(Network)
import Network

public nonisolated enum IMAPClientError: LocalizedError, Sendable {
    case invalidEndpoint
    case connectionFailed(String)
    case timeout
    case authenticationFailed(String)
    case commandFailed(String)
    case unexpectedEOF

    public var errorDescription: String? {
        switch self {
        case .invalidEndpoint:
            return String(localized: "Mail.Error.InvalidServer", table: "Integrations")
        case .connectionFailed(let detail):
            return detail.isEmpty
                ? String(localized: "Mail.Error.ConnectionFailed", table: "Integrations")
                : detail
        case .timeout:
            return String(localized: "Mail.Error.Timeout", table: "Integrations")
        case .authenticationFailed:
            return String(localized: "Mail.Error.AuthenticationFailed", table: "Integrations")
        case .commandFailed(let detail):
            return detail
        case .unexpectedEOF:
            return String(localized: "Mail.Error.ConnectionFailed", table: "Integrations")
        }
    }
}

public nonisolated struct IMAPMailboxStatus: Sendable {
    public let exists: Int
    public let uidValidity: UInt32
    public let uidNext: UInt32
}

public nonisolated struct IMAPFetchedMessage: Sendable {
    public let uid: UInt32
    public let rawData: Data
}

/// Minimal read-only IMAP4rev1 client over TLS (`NWConnection`).
/// Every fetch uses `BODY.PEEK[...]` so message read flags remain untouched on the server.
public nonisolated final class IMAPClient: @unchecked Sendable {

    private let host: String
    private let port: Int
    private let timeoutSeconds: TimeInterval
    private let queue = DispatchQueue(label: "com.tsubuzaki.SakuraRSS.IMAPClient")
    private var connection: NWConnection?
    private var receiveBuffer = Data()
    private var tagCounter = 0

    public init(host: String, port: Int = 993, timeoutSeconds: TimeInterval = 20) {
        self.host = host
        self.port = port
        self.timeoutSeconds = timeoutSeconds
    }

    public func connect() async throws {
        guard !host.isEmpty, let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else {
            throw IMAPClientError.invalidEndpoint
        }
        let parameters = NWParameters(tls: NWProtocolTLS.Options())
        let conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: parameters)
        connection = conn

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let stateBox = CompletionBox()
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + timeoutSeconds)
            timer.setEventHandler {
                if stateBox.finish() {
                    conn.cancel()
                    continuation.resume(throwing: IMAPClientError.timeout)
                }
            }
            timer.resume()

            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if stateBox.finish() {
                        timer.cancel()
                        conn.stateUpdateHandler = nil
                        continuation.resume()
                    }
                case .failed(let error):
                    if stateBox.finish() {
                        timer.cancel()
                        conn.stateUpdateHandler = nil
                        continuation.resume(throwing: IMAPClientError.connectionFailed(error.localizedDescription))
                    }
                case .cancelled:
                    if stateBox.finish() {
                        timer.cancel()
                        conn.stateUpdateHandler = nil
                        continuation.resume(throwing: IMAPClientError.connectionFailed(""))
                    }
                default:
                    break
                }
            }
            conn.start(queue: queue)
        }

        // Read the server greeting line (e.g. `* OK ...`).
        let greeting = try await readLine()
        guard greeting.uppercased().hasPrefix("* OK") || greeting.uppercased().hasPrefix("* PREAUTH") else {
            throw IMAPClientError.connectionFailed(greeting)
        }
    }

    public func login(username: String, password: String) async throws {
        let escapedUser = Self.quotedString(username)
        let escapedPass = Self.quotedString(password)
        do {
            _ = try await sendCommand("LOGIN \(escapedUser) \(escapedPass)")
        } catch let error as IMAPClientError {
            if case .commandFailed(let detail) = error {
                throw IMAPClientError.authenticationFailed(detail)
            }
            throw error
        }
    }

    public func selectInboxReadOnly() async throws -> IMAPMailboxStatus {
        let response = try await sendCommand("EXAMINE \"INBOX\"")
        var exists = 0
        var uidValidity: UInt32 = 0
        var uidNext: UInt32 = 0
        for line in response.lines {
            if let match = line.firstMatch(of: /(?i)^\*\s+(\d+)\s+EXISTS/),
               let count = Int(match.1) {
                exists = count
            }
            if let match = line.firstMatch(of: /(?i)UIDVALIDITY\s+(\d+)/),
               let validity = UInt32(match.1) {
                uidValidity = validity
            }
            if let match = line.firstMatch(of: /(?i)UIDNEXT\s+(\d+)/),
               let next = UInt32(match.1) {
                uidNext = next
            }
        }
        return IMAPMailboxStatus(exists: exists, uidValidity: uidValidity, uidNext: uidNext)
    }

    public func searchAllUIDs(sinceUID: UInt32? = nil) async throws -> [UInt32] {
        let criteria = sinceUID.map { "UID \($0):*" } ?? "ALL"
        let response = try await sendCommand("UID SEARCH \(criteria)")
        var uids: [UInt32] = []
        for line in response.lines {
            guard line.uppercased().hasPrefix("* SEARCH") else { continue }
            let remainder = line.dropFirst("* SEARCH".count)
            for token in remainder.split(whereSeparator: \.isWhitespace) {
                if let uid = UInt32(token) {
                    if let sinceUID, uid < sinceUID { continue }
                    uids.append(uid)
                }
            }
        }
        return uids.sorted()
    }

    public func fetchHeaders(uids: [UInt32]) async throws -> [IMAPFetchedMessage] {
        guard !uids.isEmpty else { return [] }
        let sequence = Self.sequenceSet(from: uids)
        let fields = "FROM SUBJECT DATE MESSAGE-ID LIST-ID LIST-UNSUBSCRIBE"
        let response = try await sendCommand("UID FETCH \(sequence) (UID BODY.PEEK[HEADER.FIELDS (\(fields))])")
        return response.fetchedMessages
    }

    public func fetchRawMessages(uids: [UInt32]) async throws -> [IMAPFetchedMessage] {
        guard !uids.isEmpty else { return [] }
        let sequence = Self.sequenceSet(from: uids)
        let response = try await sendCommand("UID FETCH \(sequence) (UID BODY.PEEK[])")
        return response.fetchedMessages
    }

    public func logout() async {
        _ = try? await sendCommand("LOGOUT")
        disconnect()
    }

    public func disconnect() {
        connection?.cancel()
        connection = nil
        receiveBuffer.removeAll()
    }

    // MARK: - Command & Response Parsing

    private struct CommandResponse {
        let lines: [String]
        let fetchedMessages: [IMAPFetchedMessage]
    }

    private func sendCommand(_ command: String) async throws -> CommandResponse {
        tagCounter += 1
        let tag = String(format: "A%04d", tagCounter)
        try await sendRaw(Data("\(tag) \(command)\r\n".utf8))

        var lines: [String] = []
        var fetchedMessages: [IMAPFetchedMessage] = []

        while true {
            let line = try await readLine()
            if line.hasPrefix("\(tag) ") {
                let remainder = String(line.dropFirst(tag.count + 1))
                if remainder.uppercased().hasPrefix("OK") {
                    return CommandResponse(lines: lines, fetchedMessages: fetchedMessages)
                }
                throw IMAPClientError.commandFailed(remainder)
            }

            if let literalSize = Self.trailingLiteralSize(in: line) {
                let literalData = try await readExactBytes(literalSize)
                let tailLine = try await readLine()
                let fullHeaderLine = line + " " + tailLine
                lines.append(fullHeaderLine)
                if let uid = Self.extractUID(from: fullHeaderLine) {
                    fetchedMessages.append(IMAPFetchedMessage(uid: uid, rawData: literalData))
                }
            } else {
                lines.append(line)
            }
        }
    }

    private func sendRaw(_ data: Data) async throws {
        guard let conn = connection else { throw IMAPClientError.unexpectedEOF }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            conn.send(content: data, completion: .contentProcessed { error in
                if let error {
                    continuation.resume(throwing: IMAPClientError.connectionFailed(error.localizedDescription))
                } else {
                    continuation.resume()
                }
            })
        }
    }

    private func readLine() async throws -> String {
        let crlf = Data([0x0D, 0x0A])
        while true {
            if let range = receiveBuffer.range(of: crlf) {
                let lineData = receiveBuffer.subdata(in: 0..<range.lowerBound)
                receiveBuffer.removeSubrange(0..<range.upperBound)
                return String(data: lineData, encoding: .utf8)
                    ?? String(data: lineData, encoding: .isoLatin1)
                    ?? ""
            }
            if let lfIndex = receiveBuffer.firstIndex(of: 0x0A) {
                let lineData = receiveBuffer.subdata(in: 0..<lfIndex)
                receiveBuffer.removeSubrange(0...lfIndex)
                return String(data: lineData, encoding: .utf8)
                    ?? String(data: lineData, encoding: .isoLatin1)
                    ?? ""
            }
            try await fillBuffer()
        }
    }

    private func readExactBytes(_ count: Int) async throws -> Data {
        while receiveBuffer.count < count {
            try await fillBuffer()
        }
        let slice = receiveBuffer.subdata(in: 0..<count)
        receiveBuffer.removeSubrange(0..<count)
        return slice
    }

    private func fillBuffer() async throws {
        guard let conn = connection else { throw IMAPClientError.unexpectedEOF }
        let chunk: Data = try await withCheckedThrowingContinuation { continuation in
            let stateBox = CompletionBox()
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + timeoutSeconds)
            timer.setEventHandler {
                if stateBox.finish() {
                    continuation.resume(throwing: IMAPClientError.timeout)
                }
            }
            timer.resume()

            conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { content, _, isComplete, error in
                guard stateBox.finish() else { return }
                timer.cancel()
                if let error {
                    continuation.resume(throwing: IMAPClientError.connectionFailed(error.localizedDescription))
                } else if let content, !content.isEmpty {
                    continuation.resume(returning: content)
                } else if isComplete {
                    continuation.resume(throwing: IMAPClientError.unexpectedEOF)
                } else {
                    continuation.resume(throwing: IMAPClientError.unexpectedEOF)
                }
            }
        }
        receiveBuffer.append(chunk)
    }

    // MARK: - IMAP Protocol Helpers

    static func quotedString(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
        return "\"\(escaped)\""
    }

    static func trailingLiteralSize(in line: String) -> Int? {
        guard line.hasSuffix("}"),
              let openBrace = line.lastIndex(of: "{") else { return nil }
        let digits = line[line.index(after: openBrace)..<line.index(before: line.endIndex)]
        return Int(digits)
    }

    static func extractUID(from line: String) -> UInt32? {
        guard let match = line.firstMatch(of: /(?i)\bUID\s+(\d+)\b/) else { return nil }
        return UInt32(match.1)
    }

    static func sequenceSet(from uids: [UInt32]) -> String {
        let sorted = Array(Set(uids)).sorted()
        guard !sorted.isEmpty else { return "" }
        var ranges: [String] = []
        var rangeStart = sorted[0]
        var previous = sorted[0]
        for uid in sorted.dropFirst() {
            if uid == previous + 1 {
                previous = uid
            } else {
                ranges.append(rangeStart == previous ? "\(rangeStart)" : "\(rangeStart):\(previous)")
                rangeStart = uid
                previous = uid
            }
        }
        ranges.append(rangeStart == previous ? "\(rangeStart)" : "\(rangeStart):\(previous)")
        return ranges.joined(separator: ",")
    }
}

private nonisolated final class CompletionBox: @unchecked Sendable {
    private let lock = NSLock()
    private var completed = false

    func finish() -> Bool {
        lock.withLock {
            guard !completed else { return false }
            completed = true
            return true
        }
    }
}
#endif
