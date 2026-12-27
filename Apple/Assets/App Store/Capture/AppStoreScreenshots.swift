import Foundation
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
        return [
            "01-more-than-rss": Stage("An open house", "シャーレの部室", run + ["allContent"], preview),
            "02-follow": Stage("Kronos News", "クロノス報道部", run + ["feeds"]),
            "03-reader": Stage("a tray of brass keys", "真ちゅうの鍵", run + ["article"]),
            "04-bookmarks": Stage("Sunset from", "ミレニアムタワーの屋上", run + ["bookmarks"])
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
        XCTAssertTrue((3...10).contains(plan.count))
        XCTAssertTrue(only.isSubset(of: Set(plan)))
        guard only.isSubset(of: Set(plan)), Set(plan) == Set(stages.keys), (3...10).contains(plan.count) else { return }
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
            try capture(name)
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
            guard message.contains("Not dispatched"), message.contains("covered by another visible element"),
                  message.contains("\"\(label)\"") else { throw error }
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

    func capture(_ name: String) throws {
        let pending = directory.appendingPathComponent(".\(name)-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: pending) }
        try drive(["screenshot", pending.path, "--pixel-density", device == "iPhone" ? "3" : "2",
                   "--normalize-status-bar"])
        let data = try Data(contentsOf: pending)
        XCTAssertGreaterThan(data.count, 10000)
        try data.write(to: directory.appendingPathComponent("\(name).png"), options: .atomic)
    }
}

let suite = XCTestSuite(forTestCaseClass: AppStoreScreenshots.self)
suite.run()
guard let result = suite.testRun,
      result.executionCount == 1, result.hasSucceeded, result.skipCount == 0 else { exit(1) }
