// swift-tools-version:6.2
//
// Hanami for hosts outside Xcode: the Windows app builds ReaderCore, Hanami behind a C interface.
// The Xcode project compiles Apple/Hanami directly and does not use this package.

import Foundation
import PackageDescription

// Hanami files that import an Apple-only framework without a `#if canImport` guard stay out of
// this build, along with resources the Apple targets bundle and services built on Apple frameworks
// (Platform/Portable stands in for them).
let appleOnlyModules: Set<String> = [
    "AppKit", "AVFoundation", "CloudKit", "CoreGraphics", "CoreImage", "CoreMedia", "CoreSpotlight",
    "CoreText", "CryptoKit", "DeclaredAgeRange", "DeviceCheck", "FaviconFinder", "FoundationModels",
    "ImageIO", "NaturalLanguage", "Network", "ObjectiveC", "os", "Security", "Speech", "SQLite3",
    "SwiftUI", "UIKit", "UniformTypeIdentifiers", "UserNotifications", "WebKit", "WidgetKit",
]

func hanamiAppleOnlyFiles(in root: String) -> [String] {
    var excluded = [
        "Assets.xcassets", "Feed Providers/Petal/Agent",
        "HTML Content Extractor/Noise Data/AdvertisementTextPatterns.json",
        "HTML Content Extractor/Noise Data/NoiseClassPatterns.json",
        "HTML Content Extractor/Noise Data/NoiseSelectors.json",
        "HTML Content Extractor/Noise Data/UnsafeInsideArticle.json",
        "Data Portability/iCloudBackupManager.swift", "Iconography", "NLP", "Notifications", "Spotlight",
        "Summarization", "Feed Providers/Reddit/RedditWebFeedScraper+ContentScript.swift",
    ]
    guard let enumerator = FileManager.default.enumerator(atPath: root) else { return excluded }
    while let path = enumerator.nextObject() as? String {
        guard path.hasSuffix(".swift"),
              let text = try? String(contentsOfFile: root + "/" + path, encoding: .utf8) else { continue }
        var previous = ""
        for line in text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let range = trimmed.range(of: "import "), trimmed.hasPrefix("import ") || trimmed.hasPrefix("@preconcurrency import ") {
                let module = String(trimmed[range.upperBound...])
                let guarded = previous.hasPrefix("#if canImport") || previous.hasPrefix("#elseif canImport")
                if appleOnlyModules.contains(module) && !guarded {
                    excluded.append(path)
                    break
                }
            }
            if !trimmed.isEmpty { previous = trimmed }
        }
    }
    return excluded
}

let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path

let package = Package(
    name: "Reader",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [
        .library(name: "ReaderCore", type: .dynamic, targets: ["ReaderBridge"]),
    ],
    dependencies: [
        .package(url: "https://github.com/stephencelis/SQLite.swift.git", exact: "0.17.0", traits: ["SQLiteSwiftCSQLite"]),
        .package(url: "https://github.com/stephencelis/CSQLite", from: "3.53.4"),
        .package(url: "https://github.com/apple/swift-crypto", from: "3.0.0"),
        .package(url: "https://github.com/scinfu/SwiftSoup", revision: "8d6ad267714cac3ae747cefdd21f7a6665006e1f"),
    ],
    targets: [
        .target(
            name: "Hanami",
            dependencies: [
                .product(name: "SQLite", package: "SQLite.swift"),
                "SwiftSoup",
                .product(name: "SQLiteSwiftCSQLite", package: "CSQLite"),
                .product(name: "Crypto", package: "swift-crypto"),
            ],
            path: "Apple/Hanami",
            exclude: hanamiAppleOnlyFiles(in: packageRoot + "/Apple/Hanami"),
            swiftSettings: [
                .defaultIsolation(MainActor.self),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
                .enableUpcomingFeature("InferIsolatedConformances"),
                .enableUpcomingFeature("MemberImportVisibility"),
            ]
        ),
        .target(
            name: "ReaderBridge",
            dependencies: ["Hanami"],
            path: "Windows/ReaderBridge"
        ),
    ],
    swiftLanguageModes: [.v6]
)
