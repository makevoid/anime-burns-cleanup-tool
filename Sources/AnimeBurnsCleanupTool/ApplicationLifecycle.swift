import AppKit
import OSLog

/// Keeps a packaged SwiftUI tool discoverable when launched or reopened from Finder, and routes
/// files opened from Finder ("Open With", Dock drops) or passed as launch arguments to the inspector.
@MainActor
final class ApplicationLifecycle: NSObject, NSApplicationDelegate {
    /// Set once the inspector window exists; URLs that arrive earlier are queued.
    var openFile: ((URL) -> Void)? { didSet { if let openFile, let url = pending.popLast() { pending.removeAll(); openFile(url) } } }
    private var pending = [URL]()
    /// ANIME_BURNS_CLEANUP_TOOL_BACKGROUND=1 lets automated UI checks run without taking focus.
    private let background = ProcessInfo.processInfo.environment["ANIME_BURNS_CLEANUP_TOOL_BACKGROUND"] == "1"

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        if !background { NSApplication.shared.activate(ignoringOtherApps: true) }
        let arguments = CommandLine.arguments.dropFirst().filter { !$0.hasPrefix("-") }
        if let path = arguments.last, FileManager.default.fileExists(atPath: path) { open(URL(fileURLWithPath: path)) }
        DispatchQueue.main.async { [background] in
            let windows = NSApplication.shared.windows.filter { $0.canBecomeMain }
            if !background { windows.first?.makeKeyAndOrderFront(nil) }
            Logger(subsystem: "com.makevoid.anime-burns-cleanup-tool", category: "lifecycle").info("Main windows created: \(windows.count)")
        }
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        if let url = urls.last(where: \.isFileURL) { open(url) }
    }
    private func open(_ url: URL) {
        if let openFile { openFile(url) } else { pending.append(url) }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { sender.windows.first(where: { $0.canBecomeMain })?.makeKeyAndOrderFront(nil) }
        return true
    }
}
