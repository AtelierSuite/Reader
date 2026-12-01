import SwiftUI
import Hanami

struct PodcastAutoDownloadControls: View {

    @AppStorage(PodcastAutoDownload.enabledKey) private var isEnabled = false
    @AppStorage(PodcastAutoDownload.keepCountKey) private var keepCount = PodcastAutoDownload.defaultKeepCount

    var onDownloadsRemoved: () -> Void = {}

    var body: some View {
        Toggle(String(localized: "Downloads.Auto", table: "Podcast"), isOn: $isEnabled)
        if isEnabled {
            Picker(String(localized: "Downloads.Auto.Keep", table: "Podcast"), selection: $keepCount) {
                ForEach(PodcastAutoDownload.keepCountOptions, id: \.self) { option in
                    Text(label(for: option))
                        .tag(option)
                }
            }
            .onChange(of: keepCount) {
                PodcastDownloadManager.shared.removeSurplusAutoDownloads()
                onDownloadsRemoved()
            }
        }
    }

    private func label(for option: Int) -> String {
        option == PodcastAutoDownload.keepAll
            ? String(localized: "Downloads.Auto.Keep.All", table: "Podcast")
            : option.formatted()
    }
}
