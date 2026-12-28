#if DEBUG && ATELIER_SCREENSHOTS && os(macOS)
import AppKit
import ScreenCaptureKit
import notify

@MainActor
enum ScreenshotWindow {
    static func staged() {
        write("staged")
    }

    static func listen() {
        guard Bundle.main.object(forInfoDictionaryKey: "AtelierScreenshotBuild") as? Bool == true,
              let token = UserDefaults.standard.string(forKey: "AtelierCaptureID").flatMap(UUID.init(uuidString:)) else {
            return
        }
        Task {
            var registration: Int32 = 0
            let name = "com.tsubuzaki.AtelierScreenshots." + token.uuidString
            guard notify_register_check(name, &registration) == NOTIFY_STATUS_OK else { return }
            defer {
                notify_cancel(registration)
                terminate()
            }
            write("listening " + token.uuidString)
            let deadline = Date().addingTimeInterval(100)
            while Date() < deadline {
                var request: UInt64 = 0
                guard notify_get_state(registration, &request) == NOTIFY_STATUS_OK else { return }
                if request != 0 {
                    do {
                        let windows = [UInt32(truncatingIfNeeded: request), UInt32(request >> 32)].filter { $0 != 0 }
                        for (index, number) in windows.enumerated() {
                            guard let window = NSApp.windows.first(where: { $0.windowNumber == number && $0.isVisible }) else {
                                throw CocoaError(.fileReadNoSuchFile)
                            }
                            let data = try await save(window: window)
                            write("image-\(index) \(data.base64EncodedString())")
                        }
                        write("ready")
                    } catch {
                        write("failed \(error.localizedDescription)")
                    }
                    return
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    private static func terminate() {
        for window in NSApp.windows {
            if let parent = window.sheetParent { parent.endSheet(window, returnCode: .cancel) }
        }
        for document in NSDocumentController.shared.documents {
            document.updateChangeCount(.changeCleared)
        }
        NSApp.terminate(nil)
    }

    private static func write(_ message: String) {
        FileHandle.standardOutput.write(Data("\nATELIER \(message)\n".utf8))
    }

    private static func save(window: NSWindow) async throws -> Data {
        let content = try await SCShareableContent.currentProcess
        guard let source = content.windows.first(where: { $0.windowID == window.windowNumber }) else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        let filter = SCContentFilter(desktopIndependentWindow: source)
        let settings = SCScreenshotConfiguration()
        settings.width = Int(source.frame.width * window.backingScaleFactor)
        settings.height = Int(source.frame.height * window.backingScaleFactor)
        settings.ignoreShadows = true
        settings.showsCursor = false
        settings.includeChildWindows = false
        let result = try await SCScreenshotManager.captureScreenshot(contentFilter: filter, configuration: settings)
        guard let image = result.sdrImage,
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return data
    }
}
#endif
