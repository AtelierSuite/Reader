import Foundation
import Observation

@Observable
@MainActor
public final class PodcastDownloadManager: NSObject, URLSessionDownloadDelegate {

    public static let shared = PodcastDownloadManager()

    public nonisolated static let backgroundSessionIdentifier = "com.tsubuzaki.SakuraRSS.PodcastDownloads"

    public var activeDownloads: [Int64: DownloadProgress] = [:]

    public var hasWorkInProgress: Bool {
        activeDownloads.values.contains { $0.state == .downloading }
    }

    /// Verified downloaded article IDs, kept in memory so row views don't
    /// query the database and filesystem on every render.
    public internal(set) var downloadedIDs: Set<Int64> = []

    public var urlSession: URLSession!
    public var downloadTasks: [Int64: URLSessionDownloadTask] = [:]
    public let fileManager = FileManager.default

    @ObservationIgnored var backgroundEventWaiters: [CheckedContinuation<Void, Never>] = []

    private override init() {
        super.init()
        self.urlSession = URLSession(
            configuration: Self.sessionConfiguration(),
            delegate: self,
            delegateQueue: nil
        )
        restoreRunningDownloads()
        Task { [weak self] in
            let ids = await Self.verifiedDownloadedIDs()
            self?.downloadedIDs.formUnion(ids)
        }
        Task.detached(priority: .utility) {
            PodcastTranscriber.removeLegacyModel()
        }
    }

    private static func sessionConfiguration() -> URLSessionConfiguration {
        #if os(iOS)
        let configuration = URLSessionConfiguration.background(withIdentifier: backgroundSessionIdentifier)
        configuration.sessionSendsLaunchEvents = true
        configuration.isDiscretionary = false
        #else
        let configuration = URLSessionConfiguration.default
        #if canImport(Darwin)
        configuration.waitsForConnectivity = true
        #endif
        #endif
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 24 * 3600
        configuration.httpAdditionalHeaders = ["User-Agent": sakuraUserAgent]
        return configuration
    }

    /// Downloads keep running while the app is closed, so a new launch has to pick them back up.
    private func restoreRunningDownloads() {
        urlSession.getAllTasks { tasks in
            let running = tasks.compactMap { task -> (PodcastDownloadTag, URLSessionDownloadTask)? in
                guard let downloadTask = task as? URLSessionDownloadTask,
                      downloadTask.state == .running || downloadTask.state == .suspended,
                      let tag = PodcastDownloadTag(taskDescription: downloadTask.taskDescription) else {
                    return nil
                }
                return (tag, downloadTask)
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                for (tag, downloadTask) in running where downloadTasks[tag.articleID] == nil {
                    downloadTasks[tag.articleID] = downloadTask
                    activeDownloads[tag.articleID] = DownloadProgress(
                        state: .downloading,
                        progress: downloadTask.progress.fractionCompleted
                    )
                }
            }
        }
    }
}
