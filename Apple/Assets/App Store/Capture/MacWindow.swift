import AppKit
import CoreGraphics

struct Window: Equatable {
    let number: Int
    let rect: CGRect

    var area: CGFloat { rect.width * rect.height }
    var record: String { "\(number) \(Int(rect.minX)) \(Int(rect.minY)) \(Int(rect.width)) \(Int(rect.height))" }
}

guard CommandLine.arguments.count >= 3 else { exit(2) }
let bundleURL = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let mode = CommandLine.arguments[2]
guard bundleURL.deletingLastPathComponent().path == "/Applications",
      let bundle = Bundle(url: bundleURL), let identifier = bundle.bundleIdentifier,
      identifier.hasPrefix("com.tsubuzaki.AtelierScreenshots."),
      bundle.object(forInfoDictionaryKey: "AtelierScreenshotBuild") as? Bool == true else { exit(3) }
func runningApp() -> NSRunningApplication? {
    NSRunningApplication.runningApplications(withBundleIdentifier: identifier).first {
        $0.bundleURL?.standardizedFileURL.path == bundleURL.standardizedFileURL.path
    }
}

func windows(_ pid: pid_t) -> [Window] {
    let visible = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
    return visible.compactMap { item -> Window? in
        guard item[kCGWindowOwnerPID as String] as? Int32 == pid,
              mode == "popover" || item[kCGWindowLayer as String] as? Int == 0,
              let number = item[kCGWindowNumber as String] as? Int,
              let bounds = item[kCGWindowBounds as String] as? [String: CGFloat],
              let xPosition = bounds["X"], let yPosition = bounds["Y"],
              let width = bounds["Width"], let height = bounds["Height"],
              width > 175, height > 100 else { return nil }
        let rect = CGRect(x: xPosition, y: yPosition, width: width, height: height)
        return Window(number: number, rect: rect)
    }.sorted { $0.area > $1.area }
}

let deadline = Date().addingTimeInterval(30)
if mode == "quit" {
    if let application = runningApp() {
        application.terminate()
        while !application.isTerminated && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
    }
    exit(runningApp() == nil ? 0 : 4)
}
guard ["auto", "main", "sheet", "popover"].contains(mode) else { exit(2) }
var previous = [Window]()
var stableSince = Date()
while Date() < deadline {
    if let application = runningApp(), application.isActive {
        let visible = windows(application.processIdentifier)
        if previous != visible {
            previous = visible
            stableSince = Date()
        }
        if let main = visible.first, main.rect.width >= 380,
           !["sheet", "popover"].contains(mode) || visible.count > 1, Date().timeIntervalSince(stableSince) >= 1.0 {
            print(main.record)
            if visible.count > 1 { print(visible[1].record) }
            exit(0)
        }
    }
    RunLoop.current.run(until: Date().addingTimeInterval(0.25))
}
let diagnostics = runningApp().map { "active=\($0.isActive) windows=\(windows($0.processIdentifier))" } ?? "closed"
FileHandle.standardError.write(Data("No stable \(mode) window for \(identifier), \(diagnostics)\n".utf8))
exit(5)
