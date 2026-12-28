#!/usr/bin/env swift

import AppKit
import CryptoKit

let scriptDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let root = ProcessInfo.processInfo.environment["SCREENSHOT_ROOT"].map { URL(fileURLWithPath: $0) } ?? scriptDir
let languages = ["en", "ja"]
let accent = color(0xD53E87)
let screenshots: [Device: [Screenshot]] = [
    .iPhone: [
        Screenshot("01-more-than-rss", "More than just RSS", "読みたい情報を一か所に"),
        Screenshot("02-follow", "Follow and organize", "フィードを整理"),
        Screenshot("03-reader", "Read in peace", "じっくり読めるリーダー"),
        Screenshot("04-bookmarks", "Bookmark anything", "なんでもブックマーク"),
        Screenshot("05-podcasts", "Podcast episodes", "ポッドキャストのエピソード"),
        Screenshot("06-list", "Club reading list", "部活のフィードリスト"),
        Screenshot("07-videos", "Video feeds", "動画フィード"),
        Screenshot("08-tabs", "Open tabs", "タブ一覧"),
    ],
    .iPad: [
        Screenshot("01-more-than-rss", "More than just RSS", "読みたい情報を一か所に"),
        Screenshot("02-follow", "Follow and organize", "フィードを整理"),
        Screenshot("03-reader", "Read in peace", "じっくり読めるリーダー"),
        Screenshot("04-bookmarks", "Bookmark anything", "なんでもブックマーク"),
        Screenshot("05-podcasts", "Podcast episodes", "ポッドキャストのエピソード"),
        Screenshot("06-list", "Club reading list", "部活のフィードリスト"),
        Screenshot("07-videos", "Video feeds", "動画フィード"),
        Screenshot("08-tabs", "Open tabs", "タブ一覧"),
    ],
    .mac: [
        Screenshot("01-more-than-rss", "More than just RSS", "読みたい情報を一か所に"),
        Screenshot("02-media", "Browse media feeds", "動画や音声のフィード"),
        Screenshot("03-reader", "Read in peace", "じっくり読めるリーダー"),
        Screenshot("04-bookmarks", "Bookmarks", "ブックマーク"),
        Screenshot("05-list", "Club reading list", "部活のフィードリスト"),
        Screenshot("06-videos", "Video feeds", "動画フィード"),
        Screenshot("07-status", "Service updates", "サービスの稼働状況"),
        Screenshot("08-later", "Read Later folder", "あとで読むフォルダ"),
    ],
]

struct Screenshot {
    let name: String
    let label: [String: String]

    init(_ name: String, _ english: String, _ japanese: String) {
        self.name = name
        label = ["en": english, "ja": japanese]
    }
}

enum Device: String, CaseIterable {
    case iPhone, iPhone63 = "iPhone 6.3", iPad, mac = "Mac", watch = "Watch"

    var source: Device { self == .iPhone63 ? .iPhone : self }
    var canvas: CGSize {
        switch self {
        case .iPhone: CGSize(width: 1242, height: 2688)
        case .iPhone63: CGSize(width: 1206, height: 2622)
        case .iPad: CGSize(width: 2064, height: 2752)
        case .mac: CGSize(width: 2880, height: 1800)
        case .watch: .zero
        }
    }

    var shots: [Screenshot] { screenshots[source] ?? [] }

    func rawDir(_ language: String) -> URL {
        root.appendingPathComponent("Raw/\(source.rawValue)/\(language)")
    }

    func outDir(_ language: String) -> URL {
        root.appendingPathComponent("\(rawValue)/\(language)")
    }
}

func require(_ condition: Bool, _ message: String) {
    if !condition {
        FileHandle.standardError.write(Data("Screenshot error: \(message)\n".utf8))
        exit(1)
    }
}

func color(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}

func shade(_ color: NSColor, by factor: CGFloat) -> NSColor {
    NSColor(srgbRed: color.redComponent * factor, green: color.greenComponent * factor,
            blue: color.blueComponent * factor, alpha: 1)
}

let gradientTop = accent
let gradientBottom = shade(accent, by: 0.69)

func load(_ url: URL) -> CGImage {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        require(false, "Missing or unreadable \(url.path)")
        exit(1)
    }
    return image
}

func bitmap(_ size: CGSize, alpha: Bool = false) -> CGContext {
    let mode: CGImageAlphaInfo = alpha ? .premultipliedLast : .noneSkipLast
    let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                            bytesPerRow: Int(size.width) * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: mode.rawValue)!
    context.interpolationQuality = .high
    return context
}

func drawFilled(_ raw: CGImage, in rect: CGRect, context: CGContext) {
    let scale = max(rect.width / CGFloat(raw.width), rect.height / CGFloat(raw.height))
    let size = CGSize(width: CGFloat(raw.width) * scale, height: CGFloat(raw.height) * scale)
    context.draw(raw, in: CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2,
                                 width: size.width, height: size.height))
}

func turnedClockwise(_ image: CGImage) -> CGImage {
    let context = bitmap(CGSize(width: image.height, height: image.width), alpha: true)
    context.translateBy(x: 0, y: CGFloat(image.width))
    context.rotate(by: -.pi / 2)
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return context.makeImage()!
}

func withShadow(_ context: CGContext, scale: CGFloat, _ draw: () -> Void) {
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -14 * scale), blur: 32 * scale,
                      color: CGColor(gray: 0, alpha: 0.31))
    draw()
    context.restoreGState()
}

func drawMac(_ device: Device, raw: CGImage, url: URL, context: CGContext) throws {
    let base = url.deletingPathExtension().path + "-sheet"
    let main = CGRect(x: 0, y: 0, width: raw.width, height: raw.height)
    var windows = [(raw, main)]
    if FileManager.default.fileExists(atPath: base + ".png") || FileManager.default.fileExists(atPath: base + ".txt") {
        let offset = try String(contentsOfFile: base + ".txt", encoding: .utf8)
            .split(whereSeparator: \.isWhitespace).compactMap { Double($0) }
        require(offset.count == 2 || (offset.count == 3 && offset[2] > 0), "Invalid sheet offset for \(url.path)")
        let sheet = load(URL(fileURLWithPath: base + ".png"))
        let pointScale = main.width / (offset.count == 3 ? offset[2] : 1440)
        let panel = CGRect(x: offset[0] * pointScale, y: offset[1] * pointScale,
                           width: CGFloat(sheet.width), height: CGFloat(sheet.height))
        require(panel.intersects(main), "A sheet must overlap its parent window")
        windows.append((sheet, panel))
    }
    let bounds = windows.reduce(main) { $0.union($1.1) }
    let scale = min((device.canvas.height - 228) / bounds.height, (device.canvas.width - 228) / bounds.width)
    let left = (device.canvas.width - bounds.width * scale) / 2
    let top = (device.canvas.height + bounds.height * scale) / 2
    for (index, window) in windows.enumerated() {
        let source = window.1
        let rect = CGRect(x: left + (source.minX - bounds.minX) * scale,
                          y: top - (source.maxY - bounds.minY) * scale,
                          width: source.width * scale, height: source.height * scale)
        require(CGRect(origin: .zero, size: device.canvas).insetBy(dx: 60, dy: 60).contains(rect), "Clipped window")
        if index != 0 {
            withShadow(context, scale: 0.8) {
                context.draw(window.0, in: rect)
            }
            continue
        }
        let radius = 34 * scale
        let clip = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        withShadow(context, scale: 1.4) {
            context.addPath(clip)
            context.setFillColor(CGColor(gray: 0.965, alpha: 1))
            context.fillPath()
        }
        context.saveGState()
        context.addPath(clip)
        context.clip()
        context.draw(window.0, in: rect)
        context.restoreGState()
    }
}

func render(_ device: Device, _ raw: CGImage, _ url: URL) throws -> CGImage {
    let context = bitmap(device.canvas)
    if device == .mac {
        let gradient = CGGradient(colorsSpace: context.colorSpace!, colors: [gradientTop.cgColor, gradientBottom.cgColor] as CFArray,
                                  locations: [0, 1])!
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: device.canvas.height), end: .zero, options: [])
        try drawMac(device, raw: raw, url: url, context: context)
    } else {
        let upright = raw.width > raw.height ? turnedClockwise(raw) : raw
        let bounds = CGRect(origin: .zero, size: device.canvas)
        let aspect = CGFloat(upright.width) / CGFloat(upright.height)
        require(abs(aspect * bounds.height / bounds.width - 1) < 0.01, "Unexpected display shape for \(url.path)")
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(bounds)
        drawFilled(upright, in: bounds, context: context)
    }
    return context.makeImage()!
}

func write(_ image: CGImage, to url: URL) throws {
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else {
        require(false, "Cannot create PNG")
        return
    }
    CGImageDestinationAddImage(destination, image, nil)
    require(CGImageDestinationFinalize(destination), "Cannot encode \(url.path)")
    try (data as Data).write(to: url, options: .atomic)
}

func inspect(_ image: CGImage, device: Device, name: String, output: Bool) {
    let width = image.width
    let height = image.height
    if device == .watch {
        require((width == 422 && height == 514) || (width == 416 && height == 496), "Invalid watch size for \(name)")
    } else if output {
        require(width == Int(device.canvas.width) && height == Int(device.canvas.height), "Wrong canvas for \(name)")
    } else {
        let ratio = Double(width) / Double(height)
        switch device {
        case .iPhone, .iPhone63:
            require(min(width, height) >= 1125 && abs(min(ratio, 1 / ratio) - 0.46) < 0.012, "Expected a full resolution Pro capture: \(name)")
        case .iPad:
            require(width >= 1600 && (0.72...0.78).contains(ratio), "Expected a portrait 13-inch iPad: \(name)")
        case .mac:
            require(width >= 1024 && (1.05...2.25).contains(ratio), "Expected a window on Mac: \(name)")
        case .watch: break
        }
    }
    if output {
        require([.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo), "Alpha in \(name)")
        require(image.colorSpace?.model == .rgb, "Expected RGB in \(name)")
    }
}

func validate(_ device: Device) {
    let shots = device.shots
    let count = device == .watch ? 3 : 8
    require(shots.count == count, "Need \(count) shots per \(device.rawValue) set")
    for (position, shot) in shots.enumerated() {
        let prefix = String(format: "%02d-", position + 1)
        require(shot.name.hasPrefix(prefix) && shot.name.range(of: #"^[0-9]{2}-[a-z0-9]+(-[a-z0-9]+)*$"#,
                options: .regularExpression) != nil, "Invalid or out-of-order ID \(shot.name)")
    }
    for language in languages {
        let labels = shots.compactMap { $0.label[language] }
        require(Set(labels).count == count, "Missing or repeated \(language) scene label")
        for label in labels {
            require(!label.isEmpty && label.rangeOfCharacter(from: .newlines) == nil &&
                    !label.contains("\t") && label == label.trimmingCharacters(in: .whitespaces), "Invalid scene label")
            let japanese = label.range(of: #"[ぁ-ヿ一-龯]"#, options: .regularExpression) != nil
            require(japanese == (language == "ja"), "Unexpected language in \(label)")
        }
    }
}

func checkIDs(_ directory: URL, expected: Set<String>, macRaw: Bool = false) throws {
    let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
    if macRaw {
        let sheets = files.filter { $0.hasSuffix("-sheet.png") || $0.hasSuffix("-sheet.txt") }
        for sheet in sheets {
            let base = String(sheet.dropLast(10))
            require(expected.contains(base + ".png") && sheets.contains(base + "-sheet.png") && sheets.contains(base + "-sheet.txt"),
                    "Unmatched sheet in \(directory.path): \(sheet)")
        }
    }
    let actual = Set(files.filter { $0.lowercased().hasSuffix(".png") && !(macRaw && $0.hasSuffix("-sheet.png")) })
    require(actual == expected, "Mismatched set \(directory.path): \(actual.symmetricDifference(expected).sorted())")
}

func fingerprint(_ image: CGImage) -> SHA256.Digest {
    let size = CGSize(width: image.width, height: image.height)
    let context = bitmap(size, alpha: true)
    context.draw(image, in: CGRect(origin: .zero, size: size))
    return SHA256.hash(data: Data(bytes: context.data!, count: context.height * context.bytesPerRow))
}

func run() throws {
    let args = CommandLine.arguments.dropFirst()
    if args.contains("--help") {
        print("compose.swift [--list | --check | --verify] [device ...]")
        print("Devices: " + Device.allCases.filter { !$0.shots.isEmpty }.map(\.rawValue).joined(separator: ", "))
        print("Set SCREENSHOT_ROOT to use a separate folder for inputs and exports.")
        return
    }
    let options = Set(args.filter { $0.hasPrefix("-") })
    require(options.isSubset(of: ["--list", "--verify", "--check"]) && options.count <= 1, "Use --list, --verify or --check")
    let requested = args.filter { !$0.hasPrefix("-") }
    let devices = requested.isEmpty ? Device.allCases.filter { screenshots[$0] != nil } : requested.compactMap(Device.init)
    require(requested.isEmpty || devices.count == requested.count, "Unknown device")
    require(!devices.isEmpty, "No devices")
    let fileManager = FileManager.default
    for device in devices {
        validate(device)
        let expected = Set(device.shots.map { $0.name + ".png" })
        if options.contains("--list") {
            for shot in device.shots { print([device.rawValue, shot.name, shot.label["en"]!, shot.label["ja"]!].joined(separator: "\t")) }
            continue
        }
        var fingerprints = Set<SHA256.Digest>()
        for language in languages {
            print("\(device.rawValue) \(language) · \(device.shots.count) shots")
            if options.contains("--check") { continue }
            let source = device.rawDir(language)
            let output = device.outDir(language)
            if device != .watch { try checkIDs(source, expected: expected, macRaw: device == .mac) }
            let drafting = !options.contains("--verify") && device != .watch
            let working = drafting ? root.appendingPathComponent(".compose-\(UUID().uuidString)") : output
            if drafting { try fileManager.createDirectory(at: working, withIntermediateDirectories: true) }
            defer {
                if drafting && working.lastPathComponent.hasPrefix(".compose-") { try? fileManager.removeItem(at: working) }
            }
            for shot in device.shots {
                try autoreleasepool {
                    let filename = shot.name + ".png"
                    let url = (device == .watch ? output : source).appendingPathComponent(filename)
                    let target = working.appendingPathComponent(filename)
                    let raw = load(url)
                    inspect(raw, device: device, name: url.path, output: false)
                    let sheet = url.deletingPathExtension().path + "-sheet.png"
                    let content = device == .mac && fileManager.fileExists(atPath: sheet)
                        ? load(URL(fileURLWithPath: sheet)) : raw
                    require(fingerprints.insert(fingerprint(content)).inserted, "Repeated capture: \(url.path)")
                    if drafting {
                        try write(render(device, raw, url), to: target)
                    }
                    let finished = load(target)
                    inspect(finished, device: device, name: target.path, output: true)
                    if options.contains("--verify"), device != .watch {
                        let reference = try render(device, raw, url)
                        require(fingerprint(finished) == fingerprint(reference), "Outdated composition: \(target.path)")
                    }
                }
            }
            try checkIDs(working, expected: expected)
            if drafting {
                try fileManager.createDirectory(at: output, withIntermediateDirectories: true)
                let extras = try fileManager.contentsOfDirectory(atPath: output.path).filter { $0.hasSuffix(".png") && !expected.contains($0) }
                require(extras.isEmpty, "Move old exports out of \(output.path): \(extras)")
                for name in expected {
                    try Data(contentsOf: working.appendingPathComponent(name)).write(to: output.appendingPathComponent(name), options: .atomic)
                }
            }
        }
    }
}

do {
    try run()
} catch {
    require(false, error.localizedDescription)
}
