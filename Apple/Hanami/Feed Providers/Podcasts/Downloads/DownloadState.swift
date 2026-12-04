import Foundation

public enum DownloadState: Sendable {
    case idle
    case downloading
    case completed
    case failed
}
