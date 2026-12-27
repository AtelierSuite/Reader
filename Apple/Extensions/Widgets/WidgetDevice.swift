import SwiftUI
import WidgetKit

enum WidgetDevice {

    static func pageSize(for family: WidgetFamily, thumbnails: Bool, columns: Int) -> Int {
        switch family {
        case .systemMedium: thumbnails ? columns : (isPhone ? 3 : 2)
        case .systemLarge: thumbnails ? columns * columns : (isPhone ? 8 : 7)
        default: 1
        }
    }

    static var isPhone: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .phone
        #else
        false
        #endif
    }
}
