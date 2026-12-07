import SwiftUI
import BurnPlayback
import UniformTypeIdentifiers

struct InspectorView: View {
    @ObservedObject var model: InspectorViewModel
    @State private var targeted = false
    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                HStack {
                    Picker("View", selection: $model.mode) { ForEach(InspectionMode.allCases) { Text($0.rawValue).tag($0) } }.frame(width: 210)
                    Toggle("Re-inspect cleaned", isOn: $model.inspectCleaned)
                    Spacer()
                    Toggle("Compare", isOn: $model.splitEnabled)
                }.padding(14).background(.bar)
                if model.playing {
                    NativeVideoPlayer(player: model.player)
                    Text("Original playback · Pause to inspect the current frame").font(.caption).padding(8)
                } else { ImageCanvas(model: model) }
                if model.video != nil { VideoTransport(model: model).padding(12).background(.bar) }
                HStack {
                    Picker("Zoom", selection: $model.zoom) { Text("Fit").tag(0.0); Text("100%").tag(1.0); Text("200%").tag(2.0) }.frame(width: 160)
                    Text("Click image to sample a reference color").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if model.processing { ProgressView().controlSize(.small) }
                }.padding(12)
            }.frame(minWidth: 650)
            InspectorSidebar(model: model).frame(minWidth: 310, idealWidth: 340, maxWidth: 390)
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Image(systemName: "cpu").foregroundStyle(.mint)
                Text(model.status).font(.caption).lineLimit(2)
                Spacer()
                if model.working { ProgressView(value: model.progress).frame(width: 100); Button("Cancel") { model.cancel() } }
            }.padding(.horizontal, 16).padding(.vertical, 9).background(.bar)
        }
        .toolbar {
            ToolbarItem(placement: .navigation) { Label("Burn Inspector", systemImage: "camera.filters").font(.headline) }
            ToolbarItem { Text(model.fileURL?.lastPathComponent ?? "Local image & video cleanup").foregroundStyle(.secondary).lineLimit(1) }
            ToolbarItem { Button { model.openPanel() } label: { Label("Open…", systemImage: "folder") }.disabled(model.working) }
            ToolbarItem { Button { model.exportPNG(kind: "cleaned") } label: { Label("Save cleaned", systemImage: "square.and.arrow.up") }.disabled(!model.canExport) }
        }
        .onChange(of: model.options) { _, _ in model.process() }
        .onChange(of: model.mode) { _, _ in model.render() }
        .onChange(of: model.inspectCleaned) { _, _ in model.render() }
        .onChange(of: model.gain) { _, _ in model.render() }
        .onChange(of: model.period) { _, _ in model.render() }
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            guard !model.working, let item = providers.first else { return false }
            _ = item.loadObject(ofClass: URL.self) { url, _ in if let url { Task { @MainActor in model.open(url) } } }
            return true
        }
        .overlay { if targeted { RoundedRectangle(cornerRadius: 12).stroke(.mint, lineWidth: 3).padding(4).allowsHitTesting(false) } }
        .alert("Burn Inspector", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("OK") { model.error = nil }
        } message: { Text(model.error ?? "") }
    }
}

struct ImageCanvas: View {
    @ObservedObject var model: InspectorViewModel
    var body: some View {
        GeometryReader { geometry in
            if let image = model.displayCG, let original = model.originalCG {
                let fit = min(geometry.size.width / CGFloat(image.width), geometry.size.height / CGFloat(image.height))
                let scale = model.zoom == 0 ? fit : model.zoom
                let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
                ScrollView([.horizontal, .vertical]) {
                    ZStack(alignment: .topLeading) {
                        Image(decorative: image, scale: 1).resizable().interpolation(.none).frame(width: size.width, height: size.height)
                        if model.splitEnabled {
                            Image(decorative: original, scale: 1).resizable().interpolation(.none).frame(width: size.width, height: size.height)
                                .mask(alignment: .leading) { Rectangle().frame(width: size.width * model.split) }
                        }
                        Circle().stroke(.white, lineWidth: 1.5).background(Circle().stroke(.black, lineWidth: 3)).frame(width: 14, height: 14)
                            .position(x: (model.probe.x + 0.5) * scale, y: (model.probe.y + 0.5) * scale).allowsHitTesting(false)
                        if model.splitEnabled {
                            Rectangle().fill(.white.opacity(0.85)).frame(width: 2, height: size.height).position(x: size.width * model.split, y: size.height / 2).allowsHitTesting(false)
                            HStack { Text("ORIGINAL"); Spacer(); Text(model.mode.rawValue.uppercased()) }.font(.system(size: 10, weight: .semibold, design: .monospaced)).padding(10).background(.black.opacity(0.55)).foregroundStyle(.white).allowsHitTesting(false)
                        }
                    }
                    .frame(width: size.width, height: size.height)
                    .contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded { value in
                        model.sample(x: min(image.width - 1, max(0, Int(value.location.x / scale))), y: min(image.height - 1, max(0, Int(value.location.y / scale))))
                    })
                    .frame(minWidth: geometry.size.width, minHeight: geometry.size.height)
                }
            } else {
                VStack(spacing: 16) {
                    Image(systemName: "photo.on.rectangle.angled").font(.system(size: 52, weight: .ultraLight)).foregroundStyle(.mint)
                    Text("See the stripes. Keep the detail.").font(.title2).fontWeight(.medium)
                    Text("Drop an image or video here\nPNG · JPEG · WebP · MP4 · MOV").multilineTextAlignment(.center).foregroundStyle(.secondary)
                    Button("Open media…") { model.openPanel() }.buttonStyle(.borderedProminent).tint(.mint)
                    Text("Native Metal processing · Files stay on this Mac").font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }.background(Color(nsColor: .underPageBackgroundColor))
        if model.splitEnabled && model.original != nil {
            HStack { Text("Before").font(.caption); Slider(value: $model.split, in: 0...1).accessibilityLabel("Before and after split"); Text("Current view").font(.caption) }.padding(.horizontal, 16).padding(.vertical, 7)
        }
    }
}

struct VideoTransport: View {
    @ObservedObject var model: InspectorViewModel
    @State private var scrub = 0.0
    var body: some View {
        if let video = model.video {
            VStack(spacing: 8) {
                Slider(value: $scrub, in: 0...Double(max(1, video.frameCount - 1)), step: 1) { editing in if !editing { model.seek(Int(scrub)) } }.disabled(model.working)
                HStack {
                    Button("−10f") { model.seek(model.frameIndex - 10) }
                    Button("−1f") { model.seek(model.frameIndex - 1) }.keyboardShortcut(.leftArrow, modifiers: [])
                    Button { model.togglePlayback() } label: { Image(systemName: model.playing ? "pause.fill" : "play.fill") }.keyboardShortcut(.space, modifiers: [])
                    Button("+1f") { model.seek(model.frameIndex + 1) }.keyboardShortcut(.rightArrow, modifiers: [])
                    Button("+10f") { model.seek(model.frameIndex + 10) }
                    Spacer()
                    Text(String(format: "Frame %d / %d · %.3fs · %.2f fps", model.frameIndex, video.frameCount - 1, video.frameTimes[model.frameIndex].seconds, video.nominalFPS)).font(.system(.caption, design: .monospaced))
                }.disabled(model.working)
            }.onChange(of: model.frameIndex) { _, value in scrub = Double(value) }
        }
    }
}
