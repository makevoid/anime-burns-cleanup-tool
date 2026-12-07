import AppKit
import OSLog

/// Keeps a packaged SwiftUI tool discoverable when launched or reopened from Finder.
@MainActor
final class ApplicationLifecycle: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
        DispatchQueue.main.async {
            let windows = NSApplication.shared.windows.filter { $0.canBecomeMain }
            windows.first?.makeKeyAndOrderFront(nil)
            Logger(subsystem: "com.makevoid.burn-inspector", category: "lifecycle").info("Main windows created: \(windows.count)")
        }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { sender.windows.first(where: { $0.canBecomeMain })?.makeKeyAndOrderFront(nil) }
        return true
    }
}
