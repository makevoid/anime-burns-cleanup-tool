import SwiftUI
import BurnPlayback
import UniformTypeIdentifiers

struct InspectorView: View {
    @ObservedObject var model: InspectorViewModel
    @State private var targeted = false
    @State private var showInspector = true

    var body: some View {
        ZStack(alignment: .bottom) {
            if model.playing {
                NativeVideoPlayer(player: model.player).background(.black)
            } else {
                ImageCanvas(model: model)
            }
            if model.video != nil {
                VideoTransport(model: model).padding(.horizontal, 24).padding(.bottom, 16)
            }
        }
        .frame(minWidth: 560, minHeight: 420)
        .background(Color(nsColor: .underPageBackgroundColor))
        .safeAreaInset(edge: .bottom, spacing: 0) { StatusBar(model: model) }
        .navigationTitle(model.fileURL?.lastPathComponent ?? (model.original == nil ? "Burn Inspector" : "Pasted Image"))
        .navigationSubtitle(subtitle)
        .inspector(isPresented: $showInspector) {
            InspectorSidebar(model: model).inspectorColumnWidth(min: 270, ideal: 300, max: 380)
        }
        .toolbar { toolbar }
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
        .overlay {
            if targeted {
                RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor, lineWidth: 3).padding(6).allowsHitTesting(false)
            }
        }
        .alert("Burn Inspector", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("OK") { model.error = nil }
        } message: { Text(model.error ?? "") }
    }

    private var subtitle: String {
        guard let image = model.original else { return "" }
        var parts = ["\(image.width) × \(image.height)"]
        if let video = model.video { parts.append("Frame \(model.frameIndex + 1) of \(video.frameCount)") }
        return parts.joined(separator: " · ")
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button { model.openPanel() } label: { Label("Open", systemImage: "plus") }
                .help("Open an image or video (⌘O)").disabled(model.working)
        }
        ToolbarItemGroup(placement: .principal) {
            ModePicker(model: model).disabled(model.original == nil || model.playing)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Toggle(isOn: $model.splitEnabled) { Label("Compare", systemImage: "rectangle.split.2x1") }
                .help("Compare with the original").disabled(model.original == nil)
            Menu {
                Picker("Zoom", selection: $model.zoom) {
                    Text("Zoom to Fit").tag(0.0)
                    Text("Actual Size").tag(1.0)
                    Text("200%").tag(2.0)
                }.pickerStyle(.inline).labelsHidden()
            } label: { Label("Zoom", systemImage: "plus.magnifyingglass") }
                .help("Zoom").disabled(model.original == nil)
            ExportMenu(model: model)
            Button { showInspector.toggle() } label: { Label("Inspector", systemImage: "sidebar.trailing") }
                .help(showInspector ? "Hide inspector" : "Show inspector")
        }
    }
}

/// View mode, as a compact segmented control: the everyday views are one click away; diagnostics live in a menu.
struct ModePicker: View {
    @ObservedObject var model: InspectorViewModel
    private enum Slot: Hashable { case original, inspect, cleaned }
    private static let diagnostics: [InspectionMode] = [.levels, .natural, .residual, .sine]
    @State private var lastDiagnostic: InspectionMode = .levels

    var body: some View {
        HStack(spacing: 6) {
            Picker("View", selection: slot) {
                Text("Original").tag(Slot.original)
                Text("Inspect").tag(Slot.inspect)
                Text("Cleaned").tag(Slot.cleaned)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            Menu {
                Picker("Diagnostic", selection: $model.mode) {
                    ForEach(Self.diagnostics) { Label($0.rawValue, systemImage: $0.symbol).tag($0) }
                    if model.maskOverlay != nil { Label(InspectionMode.mask.rawValue, systemImage: InspectionMode.mask.symbol).tag(InspectionMode.mask) }
                }.pickerStyle(.inline).labelsHidden()
                Divider()
                Toggle("Inspect Cleaned Result", isOn: $model.inspectCleaned)
            } label: {
                Text(diagnosticTitle)
            }
            .menuStyle(.borderlessButton).fixedSize()
            .help("Choose the diagnostic used by Inspect")
            .opacity(isDiagnostic ? 1 : 0.55)
        }
        .onChange(of: model.mode) { _, mode in if Self.diagnostics.contains(mode) || mode == .mask { lastDiagnostic = mode } }
    }

    private var isDiagnostic: Bool { model.mode != .original && model.mode != .cleaned }
    private var diagnosticTitle: String { (isDiagnostic ? model.mode : lastDiagnostic).rawValue + (model.inspectCleaned ? " (cleaned)" : "") }
    private var slot: Binding<Slot> {
        Binding(get: {
            switch model.mode { case .original: .original; case .cleaned: .cleaned; default: .inspect }
        }, set: { value in
            switch value {
            case .original: model.mode = .original
            case .cleaned: model.mode = .cleaned
            case .inspect: model.mode = lastDiagnostic == .mask && model.maskOverlay == nil ? .levels : lastDiagnostic
            }
        })
    }
}

struct ExportMenu: View {
    @ObservedObject var model: InspectorViewModel
    var body: some View {
        Menu {
            Button("Save Cleaned Image…") { model.exportPNG(kind: "cleaned") }
            Button("Save Current View…") { model.exportPNG(kind: "inspection") }
            Button("Save Evidence Panel…") { model.exportPNG(kind: "evidence") }
            if model.video != nil {
                Divider()
                Button("Export Cleaned Video…") { model.exportVideo() }
            }
        } label: { Label("Export", systemImage: "square.and.arrow.up") }
            .help("Export").disabled(!model.canExport || model.playing)
    }
}

struct StatusBar: View {
    @ObservedObject var model: InspectorViewModel
    var body: some View {
        HStack(spacing: 10) {
            if model.processing || model.rendering { ProgressView().controlSize(.mini) }
            Text(model.playing ? "Playing original · pause to inspect a frame" : model.status)
                .lineLimit(1).truncationMode(.middle)
                .help(model.engineName)
            Spacer()
            if model.working {
                ProgressView(value: model.progress).frame(width: 120).controlSize(.small)
                Button("Cancel") { model.cancel() }.controlSize(.small)
            }
        }
        .font(.callout).foregroundStyle(.secondary)
        .padding(.horizontal, 14).frame(height: 28)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

struct ImageCanvas: View {
    @ObservedObject var model: InspectorViewModel
    var body: some View {
        GeometryReader { geometry in
            if let image = model.displayCG, let original = model.originalCG {
                let inset: CGFloat = model.zoom == 0 ? 24 : 0
                let bottom: CGFloat = model.video == nil ? 0 : 72
                let fit = min((geometry.size.width - inset * 2) / CGFloat(image.width), (geometry.size.height - inset * 2 - bottom) / CGFloat(image.height))
                let scale = max(0.01, model.zoom == 0 ? fit : model.zoom)
                let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
                ScrollView([.horizontal, .vertical]) {
                    ZStack(alignment: .topLeading) {
                        Image(decorative: image, scale: 1).resizable().interpolation(.none).frame(width: size.width, height: size.height)
                        if model.splitEnabled {
                            Image(decorative: original, scale: 1).resizable().interpolation(.none).frame(width: size.width, height: size.height)
                                .mask(alignment: .leading) { Rectangle().frame(width: size.width * model.split) }
                        }
                        Circle().stroke(.white, lineWidth: 1.5).background(Circle().stroke(.black.opacity(0.6), lineWidth: 3)).frame(width: 14, height: 14)
                            .position(x: (model.probe.x + 0.5) * scale, y: (model.probe.y + 0.5) * scale).allowsHitTesting(false)
                    }
                    .frame(width: size.width, height: size.height)
                    .contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded { value in
                        model.sample(x: min(image.width - 1, max(0, Int(value.location.x / scale))), y: min(image.height - 1, max(0, Int(value.location.y / scale))))
                    })
                    .overlay { if model.splitEnabled { SplitHandle(split: $model.split, size: size, label: model.mode.rawValue) } }
                    .shadow(color: .black.opacity(model.zoom == 0 ? 0.18 : 0), radius: 10, y: 3)
                    .padding(.bottom, bottom)
                    .frame(minWidth: geometry.size.width, minHeight: geometry.size.height)
                }
            } else {
                EmptyState(model: model).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

/// Draggable before/after divider drawn directly on the image.
struct SplitHandle: View {
    @Binding var split: Double
    let size: CGSize
    let label: String
    var body: some View {
        let x = size.width * split
        ZStack(alignment: .topLeading) {
            Rectangle().fill(.white).frame(width: 1.5, height: size.height).shadow(color: .black.opacity(0.4), radius: 1.5)
                .position(x: x, y: size.height / 2).allowsHitTesting(false)
            Image(systemName: "chevron.left.chevron.right")
                .font(.system(size: 10, weight: .bold)).foregroundStyle(.primary)
                .frame(width: 30, height: 30).background(.regularMaterial, in: Circle())
                .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                .position(x: x, y: size.height / 2)
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("split")).onChanged { value in
                    split = min(1, max(0, value.location.x / max(1, size.width)))
                })
                .accessibilityLabel("Before and after split")
                .accessibilityValue("\(Int(split * 100)) percent")
                .accessibilityAdjustableAction { direction in
                    split = min(1, max(0, split + (direction == .increment ? 0.05 : -0.05)))
                }
            HStack {
                pill("Original").opacity(split > 0.12 ? 1 : 0)
                Spacer()
                pill(label).opacity(split < 0.88 ? 1 : 0)
            }.padding(10).allowsHitTesting(false)
        }
        .frame(width: size.width, height: size.height)
        .coordinateSpace(name: "split")
    }
    private func pill(_ text: String) -> some View {
        Text(text).font(.caption.weight(.medium)).padding(.horizontal, 8).padding(.vertical, 3)
            .background(.ultraThinMaterial, in: Capsule())
    }
}

struct EmptyState: View {
    @ObservedObject var model: InspectorViewModel
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "photo.on.rectangle.angled").font(.system(size: 56, weight: .thin)).foregroundStyle(.tertiary)
            VStack(spacing: 4) {
                Text("Open an Image or Video").font(.title2.weight(.semibold))
                Text("Drop a file here, paste an image, or press ⌘O.").foregroundStyle(.secondary)
            }
            Button("Open…") { model.openPanel() }.buttonStyle(.borderedProminent).controlSize(.large).padding(.top, 6)
            Text("Processing stays on this Mac").font(.caption).foregroundStyle(.tertiary).padding(.top, 4)
        }
    }
}

/// Floating transport: play, single-frame steps and an exact frame scrubber. ⇧← / ⇧→ jump ten frames.
struct VideoTransport: View {
    @ObservedObject var model: InspectorViewModel
    @State private var scrub = 0.0
    var body: some View {
        if let video = model.video {
            HStack(spacing: 14) {
                Button { model.seek(model.frameIndex - 1) } label: { Image(systemName: "backward.frame.fill") }
                    .keyboardShortcut(.leftArrow, modifiers: []).help("Previous frame (←) · ⇧← back 10")
                Button { model.togglePlayback() } label: {
                    Image(systemName: model.playing ? "pause.fill" : "play.fill").font(.title3).frame(width: 22)
                }
                .keyboardShortcut(.space, modifiers: []).help(model.playing ? "Pause (Space)" : "Play original (Space)")
                Button { model.seek(model.frameIndex + 1) } label: { Image(systemName: "forward.frame.fill") }
                    .keyboardShortcut(.rightArrow, modifiers: []).help("Next frame (→) · ⇧→ forward 10")
                Slider(value: $scrub, in: 0...Double(max(1, video.frameCount - 1))) { editing in if !editing { model.seek(Int(scrub.rounded())) } }
                    .controlSize(.small)
                Text("\(model.frameIndex + 1) / \(video.frameCount)")
                    .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    .frame(minWidth: 80, alignment: .trailing)
                    .help(String(format: "%.3f s · %.2f fps", video.frameTimes[model.frameIndex].seconds, video.nominalFPS))
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 18).padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.separator, lineWidth: 0.5))
            .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
            .frame(maxWidth: 640)
            .disabled(model.working)
            .background {
                // Ten-frame jumps: keyboard only, keeps the bar uncluttered.
                Group {
                    Button("") { model.seek(model.frameIndex - 10) }.keyboardShortcut(.leftArrow, modifiers: .shift)
                    Button("") { model.seek(model.frameIndex + 10) }.keyboardShortcut(.rightArrow, modifiers: .shift)
                }.opacity(0).allowsHitTesting(false).accessibilityHidden(true)
            }
            .onAppear { scrub = Double(model.frameIndex) }
            .onChange(of: model.frameIndex) { _, value in scrub = Double(value) }
        }
    }
}

extension InspectionMode {
    var symbol: String {
        switch self {
        case .original: "photo"
        case .levels: "slider.horizontal.3"
        case .natural: "paintpalette"
        case .residual: "square.stack.3d.down.right"
        case .sine: "waveform"
        case .cleaned: "sparkles"
        case .mask: "theatermask.and.paintbrush"
        }
    }
}
