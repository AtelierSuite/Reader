import Foundation

public extension PodcastDownloadManager {

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard let tag = PodcastDownloadTag(taskDescription: downloadTask.taskDescription) else { return }
        let fraction = totalBytesExpectedToWrite > 0
            ? Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
            : 0
        guard PodcastDownloadProgressThrottle.shared.shouldReport(fraction, for: tag.articleID) else { return }
        Task { @MainActor [weak self] in
            guard let self, activeDownloads[tag.articleID]?.state == .downloading else { return }
            activeDownloads[tag.articleID] = DownloadProgress(state: .downloading, progress: fraction)
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let tag = PodcastDownloadTag(taskDescription: downloadTask.taskDescription) else { return }
        PodcastDownloadProgressThrottle.shared.reset(for: tag.articleID)
        // The system deletes `location` as soon as this returns, so the file is stored here.
        let stored = Result { try Self.storeDownloadedFile(at: location, for: downloadTask, articleID: tag.articleID) }
        Task { @MainActor [weak self] in
            switch stored {
            case .success(let relativePath):
                self?.finishDownload(tag, relativePath: relativePath)
            case .failure(let error):
                self?.markFailed(articleID: tag.articleID, error: error.localizedDescription)
            }
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: (any Error)?
    ) {
        guard let tag = PodcastDownloadTag(taskDescription: task.taskDescription) else { return }
        PodcastDownloadProgressThrottle.shared.reset(for: tag.articleID)
        guard let error else { return }
        if (error as? URLError)?.code == .cancelled { return }
        Task { @MainActor [weak self] in
            self?.markFailed(articleID: tag.articleID, error: error.localizedDescription)
        }
    }

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let waiters = backgroundEventWaiters
            backgroundEventWaiters = []
            waiters.forEach { $0.resume() }
        }
    }

    private nonisolated static func storeDownloadedFile(
        at location: URL,
        for downloadTask: URLSessionDownloadTask,
        articleID: Int64
    ) throws -> String {
        if let response = downloadTask.response as? HTTPURLResponse,
           !(200..<300).contains(response.statusCode) {
            throw PodcastDownloadError.badResponse(statusCode: response.statusCode)
        }
        guard let downloadsDirectory = sharedDownloadsDirectory else {
            throw PodcastDownloadError.storageUnavailable
        }
        let fileManager = FileManager.default
        let name = filename(from: downloadTask.originalRequest?.url)
        let episodeDirectory = downloadsDirectory.appendingPathComponent("\(articleID)", isDirectory: true)
        let destination = episodeDirectory.appendingPathComponent(name)
        try fileManager.createDirectory(at: episodeDirectory, withIntermediateDirectories: true)
        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.removeItem(at: destination)
        }
        try fileManager.moveItem(at: location, to: destination)
        return "\(articleID)/\(name)"
    }
}

private nonisolated final class PodcastDownloadProgressThrottle: @unchecked Sendable {
    static let shared = PodcastDownloadProgressThrottle()

    private let lock = NSLock()
    private var lastReportedProgress: [Int64: Double] = [:]

    func shouldReport(_ fraction: Double, for articleID: Int64) -> Bool {
        lock.withLock {
            let previous = lastReportedProgress[articleID] ?? -1.0
            guard fraction >= 1.0 || fraction - previous >= 0.01 else { return false }
            lastReportedProgress[articleID] = fraction
            return true
        }
    }

    func reset(for articleID: Int64) {
        lock.withLock {
            lastReportedProgress.removeValue(forKey: articleID)
        }
    }
}
