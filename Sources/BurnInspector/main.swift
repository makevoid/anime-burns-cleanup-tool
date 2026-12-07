import SwiftUI

@main
struct BurnInspectorApp: App {
    @NSApplicationDelegateAdaptor(ApplicationLifecycle.self) private var lifecycle
    @StateObject private var model = InspectorViewModel()
    var body: some Scene {
        Window("Burn Inspector", id: "inspector") { InspectorView(model: model).frame(minWidth: 1040, minHeight: 720) }
            .defaultSize(width: 1380, height: 900)
            .commands {
                CommandGroup(replacing: .newItem) { Button("Open Media…") { model.openPanel() }.keyboardShortcut("o") }
                CommandGroup(after: .pasteboard) { Button("Paste Image") { model.paste() }.keyboardShortcut("v") }
            }
    }
}
