import Foundation

extension URLSession {

    nonisolated static let maximumPageBytes = 10 * 1024 * 1024
    nonisolated private static let nonPageTypePrefixes = [
        "video/", "audio/", "image/", "application/pdf", "application/zip"
    ]

    /// Media and oversized responses are abandoned before they are held in memory.
    nonisolated func pageData(for request: URLRequest) async throws -> (Data, URLResponse) {
        #if canImport(Darwin)
        let (bytes, response) = try await bytes(for: request)
        let contentType = (response.mimeType ?? "").lowercased()
        guard !Self.nonPageTypePrefixes.contains(where: { contentType.hasPrefix($0) }),
              response.expectedContentLength <= Int64(Self.maximumPageBytes) else {
            bytes.task.cancel()
            throw URLError(.dataLengthExceedsMaximum)
        }
        var data = Data()
        if response.expectedContentLength > 0 {
            data.reserveCapacity(Int(response.expectedContentLength))
        }
        for try await byte in bytes {
            guard data.count < Self.maximumPageBytes else {
                bytes.task.cancel()
                throw URLError(.dataLengthExceedsMaximum)
            }
            data.append(byte)
        }
        return (data, response)
        #else
        return try await data(for: request)
        #endif
    }
}
