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
    "AppKit", "AVFoundation", "CloudKit", "Compression", "CoreGraphics", "CoreImage", "CoreMedia", "CoreSpotlight",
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
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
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

/// The Apple apps' YouTube player scripts, so the Windows player runs the same page code.
let youTubePageFolders = ["YouTube Player", "Core/YouTube Player Session"]

func youTubePageSources(in root: String) -> [String] {
    youTubePageFolders.flatMap { folder in
        ((try? FileManager.default.contentsOfDirectory(atPath: root + "/Apple/App/" + folder)) ?? [])
            .filter { ["YouTubePlayerScripts", "YouTubePlayerStyles", "YouTubePlaybackPositionStore"].contains(where: $0.hasPrefix) && $0.hasSuffix(".swift") }
            .sorted().map { folder + "/" + $0 }
    }
}

func youTubePageExclusions(in root: String) -> [String] {
    let sources = Set(youTubePageSources(in: root))
    var excluded: [String] = []
    func walk(_ folder: String) {
        let path = root + "/Apple/App" + (folder.isEmpty ? "" : "/" + folder)
        for entry in (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? [] where !entry.hasPrefix(".") {
            let relative = folder.isEmpty ? entry : folder + "/" + entry
            if sources.contains(relative) { continue }
            if youTubePageFolders.contains(where: { $0 == relative || $0.hasPrefix(relative + "/") }) { walk(relative) } else { excluded.append(relative) }
        }
    }
    walk("")
    return excluded
}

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
            name: "YouTubePage",
            dependencies: ["Hanami"],
            path: "Apple/App",
            exclude: youTubePageExclusions(in: packageRoot),
            sources: youTubePageSources(in: packageRoot),
            // Its types are internal to the Apple apps; the bridge reads them through a testable import.
            swiftSettings: [.unsafeFlags(["-enable-testing"])]
        ),
        .target(
            name: "ReaderBridge",
            dependencies: ["Hanami", "YouTubePage"],
            path: "Windows/ReaderBridge"
        ),
    ],
    swiftLanguageModes: [.v6]
)
