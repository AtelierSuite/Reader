import SwiftUI
import Hanami

struct BrowserSiteIcon: View {

    let host: String
    let fallbackSymbolName: String
    let size: CGFloat
    @State private var icon: UIImage?

    init(host: String, fallbackSymbolName: String, size: CGFloat) {
        self.host = host
        self.fallbackSymbolName = fallbackSymbolName
        self.size = size
        _icon = State(initialValue: Iconography.shared.cachedIcon(for: host))
    }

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
        .task(id: host) {
            icon = await Iconography.shared.icon(for: host)
        }
    }
}
