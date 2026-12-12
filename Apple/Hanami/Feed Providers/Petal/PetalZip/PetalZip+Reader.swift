#if canImport(Compression)
import Compression
#endif
import Foundation

public nonisolated extension PetalZip {

    // MARK: - Reading

    /// Reads entries from a ZIP archive (STORE or DEFLATE). Enforces `Limits`.
    static func read(data: Data) throws -> [Entry] {
        guard let eocd = findEndOfCentralDirectory(in: data) else {
            throw ZipError.malformed
        }
        let entryCount = Int(data.readLE(UInt16.self, at: eocd + 10))
        let cdOffset = Int(data.readLE(UInt32.self, at: eocd + 16))

        guard entryCount <= Limits.maxEntryCount else {
            throw ZipError.tooLarge
        }

        var entries: [Entry] = []
        var cursor = cdOffset
        var runningTotal = 0

        for _ in 0..<entryCount {
            let header = try parseCentralDirectoryEntry(in: data, at: cursor)
            try enforceLimits(header: header, runningTotal: &runningTotal)

            let name = try readEntryName(in: data, header: header, at: cursor)
            let payload = try readEntryPayload(in: data, header: header)
            let decoded = try decodePayload(payload, header: header)

            // A deflate entry can expand past its declared size; re-check after decoding.
            guard decoded.count <= Limits.maxEntrySize else {
                throw ZipError.tooLarge
            }
            entries.append(Entry(name: name, data: decoded))

            cursor += 46 + header.nameLength + header.extraLength + header.commentLength
        }
        return entries
    }

    // MARK: - Central directory parsing

    private struct CentralDirectoryEntry {
        public let method: UInt16
        public let compressedSize: Int
        public let uncompressedSize: Int
        public let nameLength: Int
        public let extraLength: Int
        public let commentLength: Int
        public let localOffset: Int
    }

    private static func parseCentralDirectoryEntry(
        in data: Data,
        at cursor: Int
    ) throws -> CentralDirectoryEntry {
        guard cursor + 46 <= data.count else { throw ZipError.truncated }
        guard data.readLE(UInt32.self, at: cursor) == Signatures.centralDirectoryHeader else {
            throw ZipError.malformed
        }
        return CentralDirectoryEntry(
            method: data.readLE(UInt16.self, at: cursor + 10),
            compressedSize: Int(data.readLE(UInt32.self, at: cursor + 20)),
            uncompressedSize: Int(data.readLE(UInt32.self, at: cursor + 24)),
            nameLength: Int(data.readLE(UInt16.self, at: cursor + 28)),
            extraLength: Int(data.readLE(UInt16.self, at: cursor + 30)),
            commentLength: Int(data.readLE(UInt16.self, at: cursor + 32)),
            localOffset: Int(data.readLE(UInt32.self, at: cursor + 42))
        )
    }

    // MARK: - Caps

    private static func enforceLimits(
        header: CentralDirectoryEntry,
        runningTotal: inout Int
    ) throws {
        guard header.nameLength <= Limits.maxNameLength,
              header.compressedSize <= Limits.maxEntrySize,
              header.uncompressedSize <= Limits.maxEntrySize else {
            throw ZipError.tooLarge
        }
        // Use overflow-reporting add so oversized sizes can't wrap past the total cap.
        let (newTotal, overflow) = runningTotal
            .addingReportingOverflow(header.uncompressedSize)
        guard !overflow, newTotal <= Limits.maxTotalUncompressedSize else {
            throw ZipError.tooLarge
        }
        runningTotal = newTotal
    }

    // MARK: - Payload extraction

    private static func readEntryName(
        in data: Data,
        header: CentralDirectoryEntry,
        at cursor: Int
    ) throws -> String {
        let nameStart = cursor + 46
        guard nameStart + header.nameLength <= data.count else {
            throw ZipError.truncated
        }
        let nameData = data.subdata(in: nameStart..<(nameStart + header.nameLength))
        return String(data: nameData, encoding: .utf8) ?? ""
    }

    private static func readEntryPayload(
        in data: Data,
        header: CentralDirectoryEntry
    ) throws -> Data {
        guard header.localOffset + 30 <= data.count else {
            throw ZipError.truncated
        }
        let localNameLength = Int(data.readLE(UInt16.self, at: header.localOffset + 26))
        let localExtraLength = Int(data.readLE(UInt16.self, at: header.localOffset + 28))
        let (dataStart, startOverflow) = header.localOffset
            .addingReportingOverflow(30)
        guard !startOverflow else { throw ZipError.truncated }
        let (withName, nameOverflow) = dataStart.addingReportingOverflow(localNameLength)
        guard !nameOverflow else { throw ZipError.truncated }
        let (payloadStart, extraOverflow) = withName.addingReportingOverflow(localExtraLength)
        guard !extraOverflow else { throw ZipError.truncated }
        let (dataEnd, endOverflow) = payloadStart.addingReportingOverflow(header.compressedSize)
        guard !endOverflow, dataEnd <= data.count else { throw ZipError.truncated }
        return data.subdata(in: payloadStart..<dataEnd)
    }

    private static func decodePayload(
        _ payload: Data,
        header: CentralDirectoryEntry
    ) throws -> Data {
        switch header.method {
        case 0:
            return payload
        case 8:
            return try inflateDeflate(payload, expectedSize: header.uncompressedSize)
        default:
            throw ZipError.unsupportedCompression
        }
    }

    // MARK: - Inflate

    /// Streams raw DEFLATE decompression while enforcing `Limits.maxEntrySize`
    /// so a crafted archive cannot inflate gigabytes into memory before failing.
    private static func inflateDeflate(_ data: Data, expectedSize: Int) throws -> Data {
        #if canImport(Compression)
        let maxBytes = min(Limits.maxEntrySize, max(expectedSize, 0) + 64 * 1024)
        let dummyPointer = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
        defer { dummyPointer.deallocate() }
        var stream = compression_stream(
            dst_ptr: dummyPointer,
            dst_size: 0,
            src_ptr: dummyPointer,
            src_size: 0,
            state: nil
        )
        let initStatus = compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB)
        guard initStatus == COMPRESSION_STATUS_OK else {
            throw ZipError.malformed
        }
        defer { compression_stream_destroy(&stream) }

        let chunkSize = 16 * 1024
        let destinationBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: chunkSize)
        defer { destinationBuffer.deallocate() }

        var output = Data()
        output.reserveCapacity(min(expectedSize, maxBytes))

        try data.withUnsafeBytes { rawBuffer in
            let sourceBase = rawBuffer.bindMemory(to: UInt8.self).baseAddress ?? UnsafePointer(dummyPointer)
            stream.src_ptr = sourceBase
            stream.src_size = rawBuffer.count

            while true {
                stream.dst_ptr = destinationBuffer
                stream.dst_size = chunkSize
                let flags: Int32 = stream.src_size == 0 ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0
                let status = compression_stream_process(&stream, flags)
                let produced = chunkSize - stream.dst_size
                if produced > 0 {
                    if output.count + produced > maxBytes {
                        throw ZipError.tooLarge
                    }
                    output.append(destinationBuffer, count: produced)
                }
                switch status {
                case COMPRESSION_STATUS_OK:
                    if produced == 0 && stream.src_size == 0 {
                        throw ZipError.malformed
                    }
                case COMPRESSION_STATUS_END:
                    return
                default:
                    throw ZipError.malformed
                }
            }
        }

        if output.count > expectedSize {
            return output.prefix(expectedSize)
        }
        return output
        #else
        throw ZipError.unsupportedCompression
        #endif
    }

    // MARK: - EOCD Scanning

    private static func findEndOfCentralDirectory(in data: Data) -> Int? {
        guard data.count >= 22 else { return nil }
        var cursor = data.count - 22
        let minCursor = max(0, data.count - 65_557) // max comment 64 KB
        while cursor >= minCursor {
            if data.readLE(UInt32.self, at: cursor) == Signatures.endOfCentralDirectory {
                return cursor
            }
            cursor -= 1
        }
        return nil
    }
}
