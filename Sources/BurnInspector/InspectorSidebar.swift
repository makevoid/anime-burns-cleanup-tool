import SwiftUI
import BurnCore

struct InspectorSidebar: View {
    @ObservedObject var model: InspectorViewModel
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                section("INSPECT", icon: "eyedropper") {
                    Text("RGB levels expand each channel around a sampled color without spatial filtering.").font(.caption).foregroundStyle(.secondary)
                    HStack {
                        RoundedRectangle(cornerRadius: 6).fill(Color(red: Double(model.reference.x) / 255, green: Double(model.reference.y) / 255, blue: Double(model.reference.z) / 255)).frame(width: 36, height: 36)
                        VStack(alignment: .leading) {
                            Text("RGB \(Int(model.reference.x)), \(Int(model.reference.y)), \(Int(model.reference.z))").font(.system(.caption, design: .monospaced))
                            Text("x \(Int(model.probe.x)) · y \(Int(model.probe.y))").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    floatSlider("Levels gain", value: $model.gain, range: 4...32, step: 1)
                    floatSlider("Color boost", value: $model.options.chromaBoost, range: 4...48, step: 1)
                        .onChange(of: model.options.chromaBoost) { _, value in model.options.lumaBoost = (value * 0.6).rounded() }
                    floatSlider("Sine period", value: $model.period, range: 2...32, step: 1)
                    HStack { Text("Evidence spots").font(.caption); Spacer(); Button("Add", systemImage: "plus") { model.addSpot() }.disabled(model.original == nil || model.spots.count >= 4) }
                    ForEach(model.spots) { spot in
                        HStack {
                            Button(spot.name) { model.sample(x: spot.x, y: spot.y) }.buttonStyle(.plain)
                            Spacer(); Text("\(spot.x), \(spot.y)").font(.caption).foregroundStyle(.secondary)
                            Button { model.spots.removeAll { $0.id == spot.id } } label: { Image(systemName: "xmark") }.buttonStyle(.plain).accessibilityLabel("Remove \(spot.name)")
                        }
                    }
                }
                Divider()
                section("CLEAN", icon: "sparkles") {
                    Picker("Passes", selection: $model.options.passes) { ForEach(1...3, id: \.self) { Text("\($0)").tag($0) } }.pickerStyle(.segmented)
                    HStack { Text("Radius"); Spacer(); Text("\(model.options.radius) px").monospacedDigit() }.font(.caption)
                    Slider(value: Binding(get: { Double(model.options.radius) }, set: { model.options.radius = Int($0) }), in: 8...64, step: 4)
                    floatSlider("Chroma σ", value: $model.options.chromaSigma, range: 2...15, step: 0.5)
                    floatSlider("Luma σ", value: $model.options.lumaSigma, range: 2...10, step: 0.5)
                    Toggle("Subtle anti-banding dither", isOn: $model.options.dither)
                    Toggle("Flatten connected background", isOn: $model.options.flattenBackground)
                    Text("Edges and line art are protected. Background flattening is best for flat studio backgrounds.").font(.caption).foregroundStyle(.secondary)
                    Button("Reset cleanup") { model.options = CleanupOptions(); model.process() }
                }.disabled(model.working || model.playing)
                if let snapshot = model.snapshot {
                    Divider()
                    section("MEASURE", icon: "waveform.path") {
                        metric("Stripe index", before: snapshot.before.stripeScore, after: snapshot.after.stripeScore)
                        metric("Chroma σ", before: snapshot.before.chromaStandardDeviation, after: snapshot.after.chromaStandardDeviation)
                        Text(snapshot.before.sampledTiles == 0 ? "No opaque flat 24×24 tiles found; these scores are not informative." : "Measured in flat 24×24 tiles. Content changes can affect tile selection.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Divider()
                DisclosureGroup("Local AI deep cleanup") {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Optional Ollama / Molmo 3. Applied to this image or inspected frame only. MP4 export uses standard cleanup.").font(.caption).foregroundStyle(.secondary)
                        TextField("Local Ollama URL", text: $model.ollamaURL)
                        TextField("Model", text: $model.ollamaModel)
                        floatSlider("Deep chroma σ", value: $model.deepSigma, range: 7...15, step: 0.5)
                        Text("Protection radius: \(Int(model.protectRadius)) px").font(.caption)
                        Slider(value: $model.protectRadius, in: 20...120, step: 4)
                        Toggle("Include outer background", isOn: $model.deepBackground)
                        HStack { Button("Check Ollama") { model.checkOllama() }; Button("Deep clean") { model.deepClean() }.disabled(!model.canExport) }
                        if model.maskOverlay != nil { Button("Reset AI result") { model.process() } }
                    }.padding(.top, 10).disabled(model.working)
                }
                Divider()
                section("EXPORT", icon: "square.and.arrow.up") {
                    Button("Save cleaned PNG…") { model.exportPNG(kind: "cleaned") }.frame(maxWidth: .infinity)
                    Button("Save inspection view…") { model.exportPNG(kind: "inspection") }
                    Button("Save evidence panel…") { model.exportPNG(kind: "evidence") }
                    if model.video != nil {
                        Picker("MP4 quality", selection: $model.bitrate) { Text("20 Mbps").tag(20_000_000); Text("35 Mbps").tag(35_000_000); Text("50 Mbps").tag(50_000_000) }
                        Button("Clean all frames → MP4…") { model.exportVideo() }.buttonStyle(.borderedProminent).tint(.mint)
                    }
                }.disabled(!model.canExport || model.playing)
                Text(model.engineName).font(.caption2).foregroundStyle(.secondary)
            }.padding(18)
        }.background(.background)
    }
    private func section<Content: View>(_ title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) { Label(title, systemImage: icon).font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundStyle(.mint); content() }
    }
    private func floatSlider(_ title: String, value: Binding<Float>, range: ClosedRange<Float>, step: Float) -> some View {
        VStack(spacing: 4) {
            HStack { Text(title); Spacer(); Text(String(format: "%.1f", value.wrappedValue)).monospacedDigit() }.font(.caption)
            Slider(value: value, in: range, step: step)
        }
    }
    private func metric(_ title: String, before: Double, after: Double) -> some View {
        HStack { Text(title); Spacer(); Text(String(format: "%.3f → %.3f", before, after)).font(.system(.caption, design: .monospaced)) }
    }
}
