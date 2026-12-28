import Foundation
import ImageIO
import XCTest

struct Stage {
    let arguments: [String]
    let english: String
    let japanese: String
    var actions: [Action]

    init(_ english: String, _ japanese: String, _ arguments: [String] = [], _ actions: [Action] = []) {
        self.arguments = arguments
        self.english = english
        self.japanese = japanese
        self.actions = actions
    }
}

enum Action {
    case tap(String, String)
    case wait(String, String)
    case press(Double, Double)
    case hold(String, String)
}

final class AppStoreScreenshots: XCTestCase {
    let environment = ProcessInfo.processInfo.environment
    var language = "en"
    var device = "iPhone"
    var directory: URL!
    var command: URL!
    let identifier = "com.tsubuzaki.AtelierScreenshots.Reader"

    var stages: [String: Stage] {
        let run = ["-Bookmarks.DefaultFoldersCreated", "YES", "-ScreenshotRun", environment["SCREENSHOT_RUN"] ?? "", "-ScreenshotPage"]
        let preview: [Action] = device == "iPad" ? [
            .tap("Sunset from the top of Millennium Tower", "ミレニアムタワーの屋上から見た夕焼け")
        ] : []
        let tabs: Action = device == "iPad" ? .tap("Show All Tabs", "Show All Tabs") : .tap("Tabs", "タブ")
        let styles = device == "iPad" ? ["-ScreenshotVideoGrid", "YES"] : []
        func visit(_ en: String, _ ja: String, selection: Action? = nil, detail: Action? = nil) -> [Action] {
            var keys: [Action] = [.wait(en, ja)]
            if device == "iPad", let selection { keys.append(selection) }
            if device == "iPad", let detail { keys.append(detail) }
            keys.append(tabs)
            return keys
        }
        let entry: [Action] = device == "iPad" ? [
            .tap("New quantum lab opens in the Millennium Tower basement", "ミレニアムタワー地下に量子研究室が新設"),
            .wait("first reservation", "最初の予約")
        ] : []
        var tabActions = visit("An open house", "シャーレの部室", selection: preview.first)
        tabActions.append(.tap("Kronos News", "クロノス報道部"))
        tabActions += visit("An open house", "シャーレの部室", selection: .tap("An open house for every club", "シャーレの部室で見学会"),
                            detail: .wait("brass keys", "真ちゅうの鍵"))
        tabActions.append(.tap("Game Lab", "ゲーム開発日誌"))
        tabActions += visit("Tales Saga", "テイルズ", selection: .tap("Behind the pixels: drawing the forest stage", "ドット絵の裏側：森ステージの描き方"),
                            detail: .wait("twelve pixels tall", "高さ12ピクセル"))
        tabActions.append(.tap("After Hours", "放課後ラジオ"))
        tabActions += visit("Eden Treaty", "エデン条約")
        tabActions.append(.tap("Twin Plays", "モモイとミドリ"))
        tabActions += visit("speedrun", "RTA")
        tabActions.append(.tap("Trinity Post", "トリニティ通信"))
        tabActions += visit("new reading wing", "新しい閲覧棟", selection: .tap(
            "The library's new reading wing will stay open until midnight during exams",
            "図書館の新しい閲覧棟、試験期間中は深夜まで開館"
        ), detail: .wait("desk lamps", "机には明かり"))
        return [
            "01-more-than-rss": Stage("An open house", "シャーレの部室", run + ["allContent"], preview),
            "02-follow": Stage("Kronos News", "クロノス報道部", run + ["feeds"]),
            "03-reader": Stage("a tray of brass keys", "真ちゅうの鍵", run + ["article"]),
            "04-bookmarks": Stage("Sunset from", "ミレニアムタワーの屋上", run + ["bookmarks"]),
            "05-podcasts": Stage("Eden Treaty", "エデン条約", run + ["podcasts"]),
            "06-list": Stage("Engineering Department", "エンジニア部", run + ["list"], entry),
            "07-videos": Stage("speedrun", "RTA", run + ["videos"]),
            "08-tabs": Stage("6 Tabs", "6個のタブ", run + ["tabs"] + styles, tabActions)
        ]
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard let path = environment["SCREENSHOT_DIR"], !path.isEmpty else { throw XCTSkip("Run capture.sh") }
        directory = URL(fileURLWithPath: path)
        command = URL(fileURLWithPath: try XCTUnwrap(environment["AGENT_DEVICE"]))
        device = try XCTUnwrap(environment["DEVICE"])
        language = try XCTUnwrap(environment["SCREENSHOT_LANGUAGE"])
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func localized(_ english: String, _ japanese: String) -> String { language == "ja" ? japanese : english }

    @discardableResult
    func drive(_ arguments: [String]) throws -> String {
        let task = Process()
        task.executableURL = command
        task.arguments = arguments
        let output = Pipe()
        task.standardOutput = output
        task.standardError = output
        try task.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        let message = try XCTUnwrap(String(data: data, encoding: .utf8))
        guard task.terminationStatus == 0 else {
            throw NSError(domain: "AppStoreScreenshots", code: Int(task.terminationStatus),
                          userInfo: [NSLocalizedDescriptionKey: message])
        }
        return message
    }

    func testScreens() throws {
        let plan = try XCTUnwrap(environment["SCREENSHOT_IDS"]).split(separator: ",").map(String.init)
        let only = Set((environment["ONLY"] ?? "").split(separator: ",").map(String.init))
        XCTAssertEqual(Set(plan), Set(stages.keys))
        XCTAssertTrue(plan.count == 8)
        XCTAssertTrue(only.isSubset(of: Set(plan)))
        guard only.isSubset(of: Set(plan)), Set(plan) == Set(stages.keys), plan.count == 8 else { return }
        var first = true
        for name in plan where only.isEmpty || only.contains(name) {
            print("Staging \(device)/\(language)/\(name)")
            let stage = try XCTUnwrap(stages[name])
            var args = ["-AppleLanguages", "(\(language))", "-AppleLocale", localized("en_US", "ja_JP"),
                        "-ScreenshotMode", "YES", "-HidesAllTips", "YES", "-ScreenshotAppearance", "light"]
            args += stage.arguments
            let launch = ["open", identifier, "--relaunch", "--no-snapshot"] + args.flatMap { ["--launch-args", $0] }
            if first {
                try drive(launch)
                try drive(["wait", "stable", "500", "30000"])
                try drive(["home"])
                first = false
            }
            try capture(name) {
                try drive(launch)
                for action in stage.actions { try perform(action) }
                let anchor = localized(stage.english, stage.japanese)
                try waitForLabel(anchor)
                try drive(["wait", "stable", "500", "30000"])
                let tree = try waitForLabel(anchor)
                XCTAssertTrue(tree.contains(identifier), "Unexpected foreground app for \(name)")
                XCTAssertTrue(tree.localizedCaseInsensitiveContains(anchor), "Expected \(anchor) in \(name)")
                XCTAssertFalse(tree.contains("Permission Alert"))
                if let audit = environment["SCREENSHOT_HIERARCHY"] {
                    let folder = URL(fileURLWithPath: audit).appendingPathComponent("\(device)/\(language)")
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try tree.write(to: folder.appendingPathComponent("\(name).txt"), atomically: true, encoding: .utf8)
                }
            }
        }
    }

    @discardableResult
    func waitForLabel(_ label: String) throws -> String {
        let deadline = Date().addingTimeInterval(25)
        var tree = ""
        repeat {
            tree = try drive(["snapshot", "-i"])
            if tree.contains(identifier) && tree.localizedCaseInsensitiveContains(label) { return tree }
            RunLoop.current.run(until: Date().addingTimeInterval(1))
        } while Date() < deadline
        throw NSError(domain: "AppStoreScreenshots", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "Missing \(label) in \(identifier)\n\(tree.prefix(1800))"
        ])
    }

    func element(_ label: String) throws -> String {
        let tree = try waitForLabel(label)
        let matches = tree.split(separator: "\n").filter { line in
            line.split(separator: "\"", omittingEmptySubsequences: false).dropFirst().first.map(String.init) == label
        }
        if device == "iPad", let row = matches.last(where: { $0.contains("[cell]") }) {
            return String(try XCTUnwrap(row.split(separator: " ").first))
        }
        let target = try XCTUnwrap(matches.first(where: { $0.contains("[button]") }) ?? matches.first {
            !$0.contains("[application]") && !$0.hasPrefix("@e1 ")
        }, "No control for \(label)")
        return String(try XCTUnwrap(target.split(separator: " ").first))
    }

    func tap(_ label: String) throws {
        let ref = try element(label)
        do {
            try drive(["press", ref, "--settle"])
        } catch {
            let message = error.localizedDescription
            if message.contains("Not dispatched"), message.contains("expired ref frame") {
                let refreshed = try element(label)
                try drive(["press", refreshed, "--settle"])
                return
            }
            guard message.contains("Not dispatched"), message.contains("covered by another visible element"),
                  message.contains("\"\(label)\"") || message.contains("Ref \(ref) is covered") else { throw error }
            let json = try drive(["snapshot", "-i", "--json"])
            let result = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
            let data = result?["data"] as? [String: Any]
            let nodes = data?["nodes"] as? [[String: Any]]
            let controls = nodes?.filter {
                $0["hittable"] as? Bool == true && $0["label"] as? String == label &&
                    ["cell", "button"].contains($0["kind"] as? String ?? "")
            }
            guard controls?.count == 1, let frame = controls?.first?["rect"] as? [String: Double],
                  let horizontal = frame["x"], let vertical = frame["y"],
                  let width = frame["width"], let height = frame["height"] else { throw error }
            try drive(["press", String(Int(horizontal + width / 2)), String(Int(vertical + height / 2)), "--settle"])
        }
    }

    func perform(_ action: Action) throws {
        switch action {
        case .wait(let english, let japanese):
            try waitForLabel(localized(english, japanese))
        case .tap(let english, let japanese):
            let label = localized(english, japanese)
            try tap(label)
        case .press(let horizontal, let vertical):
            try drive(["press", String(horizontal), String(vertical), "--settle"])
        case .hold(let english, let japanese):
            let label = localized(english, japanese)
            try drive(["longpress", try element(label), "--settle"])
        }
    }

    enum StatusBar {
        case clear, returnLink, hardwareOverlay
    }

    func statusBar(_ data: Data) throws -> StatusBar {
        guard device == "iPhone" else { return .clear }
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let width = image.width
        let height = image.height * 55 / 1000
        let strip = try XCTUnwrap(image.cropping(to: CGRect(x: 0, y: 0, width: width, height: height)))
        let bitmap = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                                             bitmapInfo: CGImageAlphaInfo.none.rawValue))
        bitmap.draw(strip, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = try XCTUnwrap(bitmap.data).assumingMemoryBound(to: UInt8.self)
        let stride = bitmap.bytesPerRow
        var corner = [UInt8]()
        for sampleRow in (image.height * 39 / 1000)..<height {
            let row = UnsafeBufferPointer(start: pixels.advanced(by: sampleRow * stride), count: width)
            corner.append(contentsOf: row[(width * 11 / 1000)..<(width * 135 / 1000)])
        }
        let background = Int(try XCTUnwrap(corner.sorted().dropFirst(corner.count / 2).first))
        if corner.lazy.filter({ abs(Int($0) - background) > 76 }).count > corner.count / 50 {
            return .returnLink
        }
        let island = pixels.advanced(by: image.height * 31 / 1000 * stride)
        func black(_ percent: Int) -> Bool { island[width * percent / 100] < 8 }
        if !black(32) && !black(68) && [40, 46, 50, 58, 61].allSatisfy(black) {
            return .hardwareOverlay
        }
        return .clear
    }

    func capture(_ name: String, stageScene: () throws -> Void) throws {
        try stageScene()
        var reopened = false
        for attempt in 1...6 {
            let pending = directory.appendingPathComponent(".\(name)-\(UUID().uuidString).png")
            defer { try? FileManager.default.removeItem(at: pending) }
            try drive(["screenshot", pending.path, "--pixel-density", device == "iPhone" ? "3" : "2",
                       "--normalize-status-bar"])
            let data = try Data(contentsOf: pending)
            switch try statusBar(data) {
            case .clear:
                break
            case .returnLink:
                guard !reopened, attempt < 6 else { return XCTFail("Previous app still visible on \(name)") }
                print("Reopening \(name) to clear the previous app link")
                try drive(["home"])
                try stageScene()
                reopened = true
                continue
            case .hardwareOverlay:
                guard attempt < 6 else { return XCTFail("Simulator kept drawing its hardware overlay on \(name)") }
                print("Waiting for the simulator overlay to clear on \(name)")
                try drive(["wait", "stable", "500", "30000"])
                let stage = try XCTUnwrap(stages[name])
                let tree = try waitForLabel(localized(stage.english, stage.japanese))
                guard tree.contains(identifier) else { return XCTFail("Unexpected foreground app for \(name)") }
                continue
            }
            XCTAssertGreaterThan(data.count, 10000)
            try data.write(to: directory.appendingPathComponent("\(name).png"), options: .atomic)
            return
        }
    }
}

let suite = XCTestSuite(forTestCaseClass: AppStoreScreenshots.self)
suite.run()
guard let result = suite.testRun,
      result.executionCount == 1, result.hasSucceeded, result.skipCount == 0 else { exit(1) }
