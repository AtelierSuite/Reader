import SwiftUI
import Hanami

struct BrowserSiteIcon: View {

    let siteURL: String
    let fallbackSymbolName: String
    let size: CGFloat
    @State private var icon: UIImage?

    var body: some View {
        Group {
            if let icon {
                IconImage(icon, size: size, cornerRadius: BrowserIconMetrics.cornerRadius(for: size))
            } else {
                Image(systemName: fallbackSymbolName)
                    .font(.system(size: size * 0.75))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .task(id: siteURL) {
            icon = await loadIcon()
        }
    }

    private func loadIcon() async -> UIImage? {
        guard let host = URL(string: siteURL)?.host() else { return nil }
        let profileURL = AppStoreFeedIcons.appID(for: host) == nil ? siteURL : nil
        return await Iconography.shared.icon(for: host, siteURL: profileURL)
    }
}
