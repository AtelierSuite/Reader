import SwiftUI

enum DisplayStyleSkeletonPosts {

    private typealias Mark = DisplayStyleSkeletonMark

    private static var author: some View {
        HStack(spacing: 4) {
            Circle()
                .frame(width: 10, height: 10)
            Mark.line(width: 26)
        }
    }

    private static func post<Media: View>(@ViewBuilder media: () -> Media) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            author
            media()
                .padding(.leading, 14)
        }
    }

    static var carousel: some View {
        VStack(spacing: 8) {
            ForEach(0..<2, id: \.self) { _ in
                post {
                    HStack(spacing: 3) {
                        Mark.picture()
                        Mark.picture()
                            .frame(width: 10)
                    }
                    .frame(height: 24)
                }
            }
        }
    }

    static var single: some View {
        VStack(spacing: 8) {
            ForEach(0..<2, id: \.self) { _ in
                post {
                    Mark.picture()
                        .frame(height: 24)
                }
            }
        }
    }

    static var grid: some View {
        VStack(spacing: 8) {
            ForEach(0..<2, id: \.self) { _ in
                post {
                    VStack(spacing: 2) {
                        ForEach(0..<2, id: \.self) { _ in
                            HStack(spacing: 2) {
                                Mark.picture(cornerRadius: 2)
                                Mark.picture(cornerRadius: 2)
                            }
                        }
                    }
                    .frame(height: 24)
                }
            }
        }
    }

    static var photos: some View {
        VStack(alignment: .leading, spacing: 5) {
            author
            Mark.picture()
            Mark.line(width: 34)
            author
            Mark.picture()
                .frame(height: 12)
        }
    }

    static var video: some View {
        VStack(spacing: 6) {
            ForEach(0..<2, id: \.self) { _ in
                VStack(spacing: 4) {
                    Mark.picture()
                        .overlay {
                            Image(systemName: "play.fill")
                                .font(.system(size: 9))
                        }
                    HStack(spacing: 4) {
                        Circle()
                            .frame(width: 8, height: 8)
                        Mark.line()
                    }
                }
            }
        }
    }
}
