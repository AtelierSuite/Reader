#!/usr/bin/env swift

import AppKit
import CryptoKit

let scriptDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let root = ProcessInfo.processInfo.environment["SCREENSHOT_ROOT"].map { URL(fileURLWithPath: $0) } ?? scriptDir
let languages = ["en", "ja"]
let accent = color(0xD53E87)
let typeface = Typeface.serif
let frames = "Frames/iPhone "
let screenshots: [Device: [Screenshot]] = [
    .iPhone: [
        Screenshot("01-more-than-rss", "More than just RSS", "読みたい情報を一か所に"),
        Screenshot("02-follow", "Follow and organize", "フィードを整理"),
        Screenshot("03-reader", "Read in peace", "じっくり読めるリーダー"),
        Screenshot("04-bookmarks", "Bookmark anything", "なんでもブックマーク"),
    ],
    .iPad: [
        Screenshot("01-more-than-rss", "More than just RSS", "読みたい情報を一か所に"),
        Screenshot("02-follow", "Follow and organize", "フィードを整理"),
        Screenshot("03-reader", "Read in peace", "じっくり読めるリーダー"),
        Screenshot("04-bookmarks", "Bookmark anything", "なんでもブックマーク"),
    ],
    .mac: [
        Screenshot("01-more-than-rss", "More than just RSS", "読みたい情報を一か所に"),
        Screenshot("02-media", "Browse media feeds", "動画や音声のフィード"),
        Screenshot("03-reader", "Read in peace", "じっくり読めるリーダー"),
    ],
]

struct Screenshot {
    let name: String
    let headline: [String: String]

    init(_ name: String, _ english: String, _ japanese: String) {
        self.name = name
        headline = ["en": english, "ja": japanese]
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

    var scale: CGFloat { canvas.width / 1242 }
    var band: CGFloat { self == .mac ? 270 : self == .iPad ? 336 : 286 * scale }
    var fontSize: CGFloat { self == .mac ? 124 : 102 * scale }
    var textWidth: CGFloat { canvas.width * 0.89 }
    var shots: [Screenshot] { screenshots[source] ?? [] }

    func rawDir(_ language: String) -> URL {
        root.appendingPathComponent("Raw/\(source.rawValue)/\(language)")
    }

    func outDir(_ language: String) -> URL {
        root.appendingPathComponent("\(rawValue)/\(language)")
    }
}

enum Typeface { case system, rounded, serif, compact, pro, archivo }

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

func luminance(_ color: NSColor) -> CGFloat {
    func linear(_ value: CGFloat) -> CGFloat {
        value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear(color.redComponent) + 0.7152 * linear(color.greenComponent) + 0.0722 * linear(color.blueComponent)
}

let gradientTop: NSColor = {
    var factor: CGFloat = 1
    while luminance(shade(accent, by: factor)) > 0.20 { factor -= 0.005 }
    return shade(accent, by: factor)
}()
let gradientBottom = shade(gradientTop, by: 0.69)

func latinFont(_ size: CGFloat) -> NSFont {
    let system = NSFont.systemFont(ofSize: size, weight: .bold)
    switch typeface {
    case .system: return system
    case .compact: return NSFont(name: "SFCompactRounded-Bold", size: size) ?? system
    case .archivo:
        guard let font = NSFont(name: "Archivo-Bold", size: size) ?? NSFont(name: "ArchivoRoman-Bold", size: size) else {
            require(false, "Missing Archivo bold face")
            return system
        }
        return font
    case .serif, .rounded, .pro:
        let descriptor = system.fontDescriptor.withDesign(typeface == .serif ? .serif : .rounded)
        return descriptor.flatMap { NSFont(descriptor: $0, size: size) } ?? system
    }
}

func styled(_ text: String, size: CGFloat) -> NSAttributedString {
    let japaneseName = switch typeface {
    case .rounded: "TsukuARdGothic-Bold"
    case .serif: "HiraMinProN-W6"
    default: "HiraginoSans-W7"
    }
    let base = NSFont(name: japaneseName, size: size) ?? NSFont(name: "HiraginoSans-W7", size: size)!
    let descriptor = base.fontDescriptor.addingAttributes([.featureSettings: [[
        NSFontDescriptor.FeatureKey.typeIdentifier: kTextSpacingType,
        .selectorIdentifier: kAltProportionalTextSelector
    ]]])
    let japanese = NSFont(descriptor: descriptor, size: size) ?? base
    let result = NSMutableAttributedString(string: text, attributes: [.font: latinFont(size), .foregroundColor: NSColor.white])
    for (offset, unit) in text.utf16.enumerated() {
        switch unit {
        case 0x3000...0x30FF, 0x3400...0x9FFF, 0xFF00...0xFFEF:
            result.addAttribute(.font, value: japanese, range: NSRange(location: offset, length: 1))
        default: break
        }
    }
    return result
}

struct Line {
    let line: CTLine
    let ink: CGRect

    init(_ text: String, size: CGFloat) {
        line = CTLineCreateWithAttributedString(styled(text, size: size))
        ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    }
}

struct TextSet {
    let lines: [Line]
    let size: CGFloat
    let baseline: CGFloat

    init(_ device: Device, _ language: String) {
        let titles = device.shots.map { $0.headline[language]! }
        var fontSize = device.fontSize
        var fitted = titles.map { Line($0, size: fontSize) }
        while fontSize > 10 && fitted.contains(where: { $0.ink.width > device.textWidth }) {
            fontSize -= 1
            fitted = titles.map { Line($0, size: fontSize) }
        }
        size = fontSize
        lines = fitted
        let centers = lines.map { $0.ink.midY }
        let middle = device.canvas.height - device.band / 2
        baseline = (middle - (centers.min()! + centers.max()!) / 2).rounded()
        for line in lines {
            let ink = line.ink.offsetBy(dx: device.canvas.width / 2 - line.ink.midX, dy: baseline)
            require(ink.width > 0 && ink.height > 0 && ink.width <= device.textWidth, "Invalid headline width")
            require(ink.minY > device.canvas.height - device.band && ink.maxY < device.canvas.height, "Headline clipped")
            require(abs(ink.midY - middle) <= device.band * 0.035, "Headline not optically centered")
        }
    }

    func draw(_ index: Int, device: Device, in context: CGContext) {
        let line = lines[index]
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: (device.canvas.width / 2 - line.ink.midX).rounded(), y: baseline)
        CTLineDraw(line.line, context)
    }
}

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

let hardware = load(scriptDir.appendingPathComponent(frames + "Hardware@2x.png"))
let display = load(scriptDir.appendingPathComponent(frames + "Display@2x.png"))

func withShadow(_ context: CGContext, scale: CGFloat, _ draw: () -> Void) {
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -14 * scale), blur: 32 * scale,
                      color: CGColor(gray: 0, alpha: 0.31))
    draw()
    context.restoreGState()
}

func drawPhone(_ device: Device, raw: CGImage, context: CGContext) {
    let upright = raw.width > raw.height ? turnedClockwise(raw) : raw
    let scale = min((device.canvas.height - device.band - 92 * device.scale) / CGFloat(hardware.height),
                    device.canvas.width * 0.89 / CGFloat(hardware.width))
    let size = CGSize(width: CGFloat(hardware.width) * scale, height: CGFloat(hardware.height) * scale)
    let rect = CGRect(x: (device.canvas.width - size.width) / 2, y: device.canvas.height - device.band - size.height,
                      width: size.width, height: size.height)
    withShadow(context, scale: device.scale) { context.draw(hardware, in: rect) }
    let screen = rect.insetBy(dx: CGFloat(hardware.width - display.width) * scale / 2,
                              dy: CGFloat(hardware.height - display.height) * scale / 2)
    context.saveGState()
    context.clip(to: screen, mask: display)
    drawFilled(upright, in: screen, context: context)
    context.restoreGState()
}

func drawPad(_ device: Device, raw: CGImage, context: CGContext) {
    let aspect = CGFloat(raw.height) / CGFloat(raw.width)
    let available = device.canvas.height - device.band - 90
    let width = min(device.canvas.width * 0.902, available / (0.94 * aspect + 0.06))
    let bezel = width * 0.030
    let height = (width - 2 * bezel) * CGFloat(raw.height) / CGFloat(raw.width) + 2 * bezel
    let rect = CGRect(x: (device.canvas.width - width) / 2, y: device.canvas.height - device.band - height,
                      width: width, height: height)
    require(rect.minY >= 89, "Clipped iPad")
    let radius = width * 0.05
    let frame = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    withShadow(context, scale: 1.35) {
        context.addPath(frame)
        context.setFillColor(color(0x1C1C1E).cgColor)
        context.fillPath()
    }
    context.addPath(frame)
    context.setStrokeColor(color(0x69696C).cgColor)
    context.setLineWidth(4)
    context.strokePath()
    let screen = rect.insetBy(dx: bezel, dy: bezel)
    context.saveGState()
    context.addPath(CGPath(roundedRect: screen, cornerWidth: radius - bezel, cornerHeight: radius - bezel, transform: nil))
    context.clip()
    drawFilled(raw, in: screen, context: context)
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
    let scale = min((device.canvas.height - device.band - 114) / bounds.height, (device.canvas.width - 228) / bounds.width)
    let left = (device.canvas.width - bounds.width * scale) / 2
    for (index, window) in windows.enumerated() {
        let source = window.1
        let rect = CGRect(x: left + (source.minX - bounds.minX) * scale,
                          y: device.canvas.height - device.band - (source.maxY - bounds.minY) * scale,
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

func render(_ device: Device, _ raw: CGImage, _ url: URL, text: TextSet, index: Int) throws -> CGImage {
    let context = bitmap(device.canvas)
    let gradient = CGGradient(colorsSpace: context.colorSpace!, colors: [gradientTop.cgColor, gradientBottom.cgColor] as CFArray,
                              locations: [0, 1])!
    context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: device.canvas.height), end: .zero, options: [])
    switch device {
    case .iPhone, .iPhone63: drawPhone(device, raw: raw, context: context)
    case .iPad: drawPad(device, raw: raw, context: context)
    case .mac: try drawMac(device, raw: raw, url: url, context: context)
    case .watch: break
    }
    text.draw(index, device: device, in: context)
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
    require((3...10).contains(shots.count), "Need 3–10 shots per \(device.rawValue) set")
    require(Set(shots.map(\.name)).count == shots.count, "Duplicate shot ID")
    for language in languages {
        let titles = shots.compactMap { $0.headline[language] }
        require(titles.count == shots.count && Set(titles).count == shots.count, "Missing or duplicate \(language) headline")
        for (shot, title) in zip(shots, titles) {
            require(shot.name.range(of: #"^[0-9]{2}-[a-z0-9]+(-[a-z0-9]+)*$"#, options: .regularExpression) != nil, "Invalid ID \(shot.name)")
            require(!title.isEmpty && title.rangeOfCharacter(from: .newlines) == nil && title == title.trimmingCharacters(in: .whitespaces), "Invalid headline \(title)")
            let hasJapanese = title.range(of: #"[ぁ-ヿ一-龯]"#, options: .regularExpression) != nil
            require(hasJapanese == (language == "ja"), "Wrong language in \(title)")
            require(title.count <= (language == "ja" ? 14 : 26), "Headline too long: \(title)")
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
    if typeface == .archivo {
        let font = scriptDir.appendingPathComponent("Fonts/Archivo-Bold.ttf")
        CTFontManagerRegisterFontsForURL(font as CFURL, .process, nil)
    }
    let fileManager = FileManager.default
    for device in devices {
        validate(device)
        let expected = Set(device.shots.map { $0.name + ".png" })
        if options.contains("--list") {
            for shot in device.shots { print([device.rawValue, shot.name, shot.headline["en"]!, shot.headline["ja"]!].joined(separator: "\t")) }
            continue
        }
        var fingerprints = Set<SHA256.Digest>()
        for language in languages {
            let text = device == .watch ? nil : TextSet(device, language)
            if let text {
                print("\(device.rawValue) \(language) · \(device.shots.count) shots · \(Int(text.size)) px · baseline \(Int(device.canvas.height - text.baseline))")
            }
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
            for (index, shot) in device.shots.enumerated() {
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
                    if drafting, let text {
                        try write(render(device, raw, url, text: text, index: index), to: target)
                    }
                    let finished = load(target)
                    inspect(finished, device: device, name: target.path, output: true)
                    if options.contains("--verify"), let text {
                        let reference = try render(device, raw, url, text: text, index: index)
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
