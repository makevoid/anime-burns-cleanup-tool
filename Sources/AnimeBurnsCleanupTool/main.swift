import SwiftUI

@main
struct AnimeBurnsCleanupToolApp: App {
    @NSApplicationDelegateAdaptor(ApplicationLifecycle.self) private var lifecycle
    @StateObject private var model = InspectorViewModel()
    var body: some Scene {
        Window("AnimeBurnsCleanupTool", id: "inspector") { InspectorView(model: model).frame(minWidth: 900, minHeight: 600)
                .onAppear { lifecycle.openFile = { [model] url in model.open(url) } }
        }
            .defaultSize(width: 1380, height: 900)
            .windowToolbarStyle(.unified)
            .commands {
                CommandGroup(replacing: .newItem) { Button("Open…") { model.openPanel() }.keyboardShortcut("o") }
                CommandGroup(replacing: .saveItem) {
                    Button("Save Cleaned Image…") { model.exportPNG(kind: "cleaned") }.keyboardShortcut("s").disabled(!model.canExport)
                    Button("Export Cleaned Video…") { model.exportVideo() }.keyboardShortcut("e", modifiers: [.command, .shift])
                        .disabled(!model.canExport || model.video == nil)
                }
                CommandGroup(after: .pasteboard) { Button("Paste Image") { model.paste() }.keyboardShortcut("v") }
                CommandGroup(before: .toolbar) {
                    Toggle("Compare with Original", isOn: $model.splitEnabled).keyboardShortcut("k")
                        .disabled(!model.canCompare)
                    Divider()
                    Button("Zoom to Fit") { model.zoom = 0 }.keyboardShortcut("0")
                    Button("Actual Size") { model.zoom = 1 }.keyboardShortcut("1")
                    Button("Zoom 200%") { model.zoom = 2 }.keyboardShortcut("2")
                    Divider()
                }
                InspectorCommands()
            }
        Settings { SettingsView(model: model) }
    }
}
