import Foundation
import Hanami

/// Widget extensions are hard-killed at roughly 30 MB, and thumbnailing a very
/// large PNG/GIF source can transiently decode near full size, so oversized
/// sources are skipped instead of decoded.
enum WidgetImageBudget {

    static let maxSourceBytes = 4 * 1024 * 1024

    static func isWithinBudget(_ data: Data) -> Bool {
        data.count <= maxSourceBytes
    }

    static func isWithinBudget(byteCount: Int?) -> Bool {
        guard let byteCount else { return false }
        return byteCount <= maxSourceBytes
    }

    static func downloadBounded(url: URL) async -> Data? {
        guard let (bytes, response) = try? await URLSession.sakuraImages.bytes(
            for: .sakuraImage(url: url)
        ) else {
            return nil
        }
        let expectedLength = response.expectedContentLength
        if expectedLength > Int64(maxSourceBytes) {
            return nil
        }
        var data = Data()
        if expectedLength > 0 {
            data.reserveCapacity(min(Int(expectedLength), maxSourceBytes))
        }
        do {
            for try await byte in bytes {
                if data.count >= maxSourceBytes {
                    return nil
                }
                data.append(byte)
            }
        } catch {
            return nil
        }
        return data.isEmpty ? nil : data
    }
}
