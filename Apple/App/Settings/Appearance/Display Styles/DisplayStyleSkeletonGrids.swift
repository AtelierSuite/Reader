import SwiftUI

enum DisplayStyleSkeletonGrids {

    private typealias Mark = DisplayStyleSkeletonMark

    static var magazine: some View {
        VStack(spacing: 6) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: 5) {
                    ForEach(0..<2, id: \.self) { _ in
                        VStack(spacing: 3) {
                            Mark.picture()
                            Mark.line(height: 3)
                        }
                    }
                }
            }
        }
    }

    static var masonry: some View {
        HStack(alignment: .top, spacing: 5) {
            column(heights: [30, 18, 26])
            column(heights: [18, 34, 22])
        }
    }

    private static func column(heights: [CGFloat]) -> some View {
        VStack(spacing: 5) {
            ForEach(heights.indices, id: \.self) { index in
                Mark.picture()
                    .frame(height: heights[index])
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .clipped()
    }

    static var grid: some View {
        VStack(spacing: 3) {
            ForEach(0..<4, id: \.self) { _ in
                HStack(spacing: 3) {
                    ForEach(0..<3, id: \.self) { _ in
                        Mark.picture(cornerRadius: 2)
                            .aspectRatio(1, contentMode: .fit)
                    }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    static var cards: some View {
        ZStack {
            Mark.picture(cornerRadius: 6)
                .padding(.horizontal, 8)
                .offset(y: -10)
                .opacity(0.5)
            Mark.picture(cornerRadius: 6)
                .padding(.horizontal, 4)
                .offset(y: -5)
                .opacity(0.7)
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .opacity(0.45)
                .overlay(alignment: .bottom) {
                    VStack(spacing: 3) {
                        Mark.line()
                        Mark.line(width: 24)
                    }
                    .padding(6)
                }
        }
        .padding(.top, 12)
    }

    static var scroll: some View {
        Mark.picture(cornerRadius: 6)
            .overlay(alignment: .bottomLeading) {
                VStack(spacing: 3) {
                    Mark.line(width: 30)
                    Mark.line(width: 22)
                }
                .padding(6)
            }
            .overlay(alignment: .trailing) {
                VStack(spacing: 5) {
                    ForEach(0..<3, id: \.self) { _ in
                        Circle()
                            .frame(width: 7, height: 7)
                    }
                }
                .padding(5)
            }
    }
}
