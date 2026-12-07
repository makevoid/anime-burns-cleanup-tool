import SwiftUI

/// Preferences window (⌘,): rarely changed export and local AI configuration.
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
                Section {
                    TextField("Ollama URL", text: $model.ollamaURL)
                    TextField("Model", text: $model.ollamaModel)
                    HStack {
                        Spacer()
                        Button("Check Connection") { model.checkOllama() }.disabled(model.working)
                    }
                } footer: {
                    Text("Loopback addresses only. Models are never downloaded automatically.").font(.caption).foregroundStyle(.secondary)
                }
                Section("Deep Clean") {
                    LabeledContent("Strength") {
                        Slider(value: $model.deepSigma, in: 7...15, step: 0.5) { EmptyView() } minimumValueLabel: { Text("7") } maximumValueLabel: { Text("15") }
                    }
                    LabeledContent("Face & text protection") {
                        Slider(value: $model.protectRadius, in: 20...120, step: 4) { EmptyView() } minimumValueLabel: { Text("20") } maximumValueLabel: { Text("120") }
                    }
                    Toggle("Include outer background", isOn: $model.deepBackground)
                }
            }
            .formStyle(.grouped)
            .tabItem { Label("Local AI", systemImage: "wand.and.stars") }

            Form {
                LabeledContent("Engine", value: model.engineName)
            }
            .formStyle(.grouped)
            .tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 460, height: 340)
    }
}
