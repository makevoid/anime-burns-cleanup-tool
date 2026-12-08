import SwiftUI

/// Preferences window (⌘,): rarely changed export configuration.
struct SettingsView: View {
    @ObservedObject var model: InspectorViewModel
    var body: some View {
        TabView {
            Form {
                Picker("Video quality", selection: $model.bitrate) {
                    Text("Good · 20 Mbps").tag(20_000_000)
                    Text("High · 35 Mbps").tag(35_000_000)
                    Text("Maximum · 50 Mbps").tag(50_000_000)
                }
                Text("Videos are exported as H.264 MP4 with the original audio. Higher bitrates reduce added banding.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            .tabItem { Label("Export", systemImage: "square.and.arrow.up") }

            Form {
                LabeledContent("Engine", value: model.engineName)
            }
            .formStyle(.grouped)
            .tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 460, height: 340)
    }
}
