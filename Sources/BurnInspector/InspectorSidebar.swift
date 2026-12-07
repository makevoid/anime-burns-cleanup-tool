import SwiftUI
import BurnCore

/// Trailing inspector. Shows only what matters for the current view; fine-tuning is folded away.
struct InspectorSidebar: View {
    @ObservedObject var model: InspectorViewModel
    @AppStorage("inspector.showAdvancedCleanup") private var showAdvanced = false
    @AppStorage("inspector.showSpots") private var showSpots = false
    @AppStorage("inspector.showAI") private var showAI = false

    var body: some View {
        Form {
            if let snapshot = model.snapshot { resultSection(snapshot) }
            cleanupSection
            if model.mode != .original && model.mode != .cleaned { inspectSection }
            evidenceSection
            aiSection
            if model.video != nil { videoSection }
        }
        .formStyle(.grouped)
        .controlSize(.small)
        .disabled(model.original == nil)
    }

    // MARK: Sections

    private func resultSection(_ snapshot: AnalysisSnapshot) -> some View {
        Section {
            let before = snapshot.before.stripeScore, after = snapshot.after.stripeScore
            let informative = snapshot.before.sampledTiles > 0 && before > 0
            if informative {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(Int(((1 - after / before) * 100).rounded()))%")
                            .font(.system(size: 28, weight: .semibold, design: .rounded)).monospacedDigit()
                        Text("fewer stripes").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        metric("Stripes", before, after)
                        metric("Chroma σ", snapshot.before.chromaStandardDeviation, snapshot.after.chromaStandardDeviation)
                    }
                }
                .help("Measured in flat 24×24 tiles. Content changes can affect tile selection.")
            } else {
                Label("No flat areas to measure", systemImage: "chart.bar.xaxis").foregroundStyle(.secondary)
                    .help("No opaque flat 24×24 tiles were found, so stripe scores are not informative.")
            }
        }
    }

    private var cleanupSection: some View {
        Section {
            Picker("Strength", selection: $model.options.passes) {
                Text("Light").tag(1); Text("Medium").tag(2); Text("Strong").tag(3)
            }
            .pickerStyle(.segmented)
            .help("Number of edge-preserving cleanup passes")
            DisclosureGroup("Fine-Tune", isExpanded: $showAdvanced) {
                slider("Radius", value: Binding(get: { Float(model.options.radius) }, set: { model.options.radius = Int($0) }), range: 8...64, step: 4, format: "%.0f px")
                slider("Chroma σ", value: $model.options.chromaSigma, range: 2...15, step: 0.5)
                slider("Luma σ", value: $model.options.lumaSigma, range: 2...10, step: 0.5)
                Toggle("Anti-banding dither", isOn: $model.options.dither)
                Toggle("Flatten background", isOn: $model.options.flattenBackground)
                    .help("Best for flat studio backgrounds connected to the image border.")
                HStack {
                    Spacer()
                    Button("Restore Defaults") { model.options = CleanupOptions() }
                        .disabled(model.options == CleanupOptions())
                }
            }
        } header: {
            Text("Cleanup").help("Edge-preserving: line art and text edges are protected.")
        }
        .disabled(model.working || model.playing)
    }

    @ViewBuilder private var inspectSection: some View {
        Section("Inspect") {
            switch model.mode {
            case .levels:
                LabeledContent("Reference") {
                    HStack(spacing: 8) {
                        Text("\(Int(model.reference.x)) \(Int(model.reference.y)) \(Int(model.reference.z))")
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color(red: Double(model.reference.x) / 255, green: Double(model.reference.y) / 255, blue: Double(model.reference.z) / 255))
                            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.separator))
                            .frame(width: 22, height: 16)
                    }
                }
                .help("Click a flat area of the image to set the reference color (x \(Int(model.probe.x)), y \(Int(model.probe.y))).")
                slider("Gain", value: $model.gain, range: 4...32, step: 1, format: "%.0f×")
            case .natural, .residual:
                slider("Boost", value: $model.options.chromaBoost, range: 4...48, step: 1, format: "%.0f")
                    .onChange(of: model.options.chromaBoost) { _, value in model.options.lumaBoost = (value * 0.6).rounded() }
            case .sine:
                slider("Period", value: $model.period, range: 2...32, step: 1, format: "%.0f")
            default:
                EmptyView()
            }
            Toggle("Inspect cleaned result", isOn: $model.inspectCleaned)
        }
    }

    private var evidenceSection: some View {
        Section {
            DisclosureGroup(isExpanded: $showSpots) {
                ForEach(model.spots) { spot in
                    HStack {
                        Button(spot.name) { model.sample(x: spot.x, y: spot.y) }.buttonStyle(.plain)
                        Spacer()
                        Text("\(spot.x), \(spot.y)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        Button { model.spots.removeAll { $0.id == spot.id } } label: { Image(systemName: "minus.circle.fill") }
                            .buttonStyle(.borderless).foregroundStyle(.secondary).accessibilityLabel("Remove \(spot.name)")
                    }
                }
                Button { model.addSpot() } label: { Label("Add Selected Point", systemImage: "plus") }
                    .buttonStyle(.borderless)
                    .disabled(model.original == nil || model.spots.count >= 4)
            } label: {
                LabeledContent("Evidence Spots") { Text("\(model.spots.count) of 4").foregroundStyle(.secondary) }
            }
        }
    }

    private var aiSection: some View {
        Section {
            DisclosureGroup(isExpanded: $showAI) {
                Text("Uses a local Ollama model for this image or frame only. Video export uses standard cleanup.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    if model.maskOverlay != nil {
                        Button("Reset") { model.process() }
                        Button("Show Mask") { model.mode = .mask }
                    }
                    Spacer()
                    SettingsLink { Text("Settings…") }
                    Button("Deep Clean") { model.deepClean() }.buttonStyle(.borderedProminent).disabled(!model.canExport)
                }
            } label: {
                Label("Local AI Deep Clean", systemImage: "wand.and.stars")
            }
        }
        .disabled(model.working || model.playing)
    }

    private var videoSection: some View {
        Section {
            Button { model.exportVideo() } label: {
                Label("Export Cleaned Video…", systemImage: "film.stack").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).controlSize(.regular)
            .disabled(!model.canExport || model.playing)
        } footer: {
            Text("Cleans every frame and keeps the audio. Quality is set in Settings.").font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: Rows

    private func slider(_ title: String, value: Binding<Float>, range: ClosedRange<Float>, step: Float, format: String = "%.1f") -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text(String(format: format, value.wrappedValue)).monospacedDigit().foregroundStyle(.secondary)
            }
            // Rounded binding instead of `step:` so macOS doesn't draw a tick mark per value.
            Slider(value: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = ($0 / step).rounded() * step }), in: range).labelsHidden()
        }
    }

    private func metric(_ title: String, _ before: Double, _ after: Double) -> some View {
        HStack(spacing: 6) {
            Text(title).foregroundStyle(.secondary)
            Text(String(format: "%.2f → %.2f", before, after)).monospacedDigit()
        }
        .font(.caption)
    }
}
