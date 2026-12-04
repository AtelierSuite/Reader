import Foundation

public enum PodcastDownloadError: Error {
    case storageUnavailable
    case badResponse(statusCode: Int)
}
