import SwiftUI

enum DisplayStyleSkeletonLists {

    private typealias Mark = DisplayStyleSkeletonMark

    static var inbox: some View {
        VStack(spacing: 7) {
            ForEach(0..<4, id: \.self) { _ in
                HStack(spacing: 5) {
                    Mark.picture()
                        .frame(width: 15, height: 15)
                    VStack(spacing: 3) {
                        Mark.line()
                        Mark.line(width: 22)
                            .opacity(0.45)
                    }
                }
            }
        }
    }

    static var compact: some View {
        VStack(spacing: 6) {
            ForEach(0..<8, id: \.self) { index in
                Mark.line(width: index.isMultiple(of: 3) ? 38 : nil)
            }
        }
    }

    static var timeline: some View {
        HStack(alignment: .top, spacing: 5) {
            Capsule()
                .opacity(0.45)
                .frame(width: 2)
                .overlay {
                    VStack(spacing: 0) {
                        ForEach(0..<4, id: \.self) { _ in
                            Circle()
                                .frame(width: 7, height: 7)
                                .frame(maxHeight: .infinity)
                        }
                    }
                }
                .frame(width: 7)
            VStack(spacing: 0) {
                ForEach(0..<4, id: \.self) { index in
                    VStack(spacing: 3) {
                        Mark.line()
                        Mark.line(width: index.isMultiple(of: 2) ? 24 : 32)
                            .opacity(0.45)
                    }
                    .frame(maxHeight: .infinity)
                }
            }
        }
    }

    static var feedCompact: some View {
        VStack(spacing: 8) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(alignment: .top, spacing: 5) {
                    VStack(spacing: 3) {
                        Mark.line(width: 18, height: 3)
                            .opacity(0.45)
                        Mark.line()
                        Mark.line(width: 20)
                    }
                    Mark.picture()
                        .frame(width: 18, height: 18)
                }
            }
        }
    }

    static var podcast: some View {
        VStack(spacing: 7) {
            ForEach(0..<4, id: \.self) { _ in
                HStack(spacing: 5) {
                    Mark.picture()
                        .frame(width: 15, height: 15)
                    Mark.line()
                    Circle()
                        .strokeBorder(lineWidth: 2)
                        .frame(width: 10, height: 10)
                }
            }
        }
    }
}
