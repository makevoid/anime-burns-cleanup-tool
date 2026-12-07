import SwiftUI
import AppKit
import AVFoundation
import UniformTypeIdentifiers
import BurnCore
import BurnMedia
import BurnOllama

@MainActor
final class InspectorViewModel: ObservableObject {
    let services: AppServices
    @Published var options = CleanupOptions()
    @Published var mode: InspectionMode = .cleaned
    @Published var inspectCleaned = false
    @Published var splitEnabled = true
    @Published var split = 0.5
    @Published var zoom = 0.0
    @Published var gain: Float = 15
    @Published var period: Float = 10
    @Published var reference = SIMD3<Float>(239, 189, 166)
    @Published var probe = CGPoint.zero
    @Published var spots = [InspectionSpot]()
    @Published private(set) var original: PixelImage?
    @Published private(set) var originalCG: CGImage?
    @Published private(set) var displayCG: CGImage?
    @Published private(set) var snapshot: AnalysisSnapshot?
    @Published private(set) var video: VideoSource?
    @Published private(set) var fileURL: URL?
    @Published private(set) var frameIndex = 0
    @Published private(set) var processing = false
    @Published private(set) var working = false
    @Published private(set) var rendering = false
    @Published private(set) var playing = false
    @Published var progress = 0.0
    @Published var status = "Open an image or video to begin."
    @Published var error: String?
    // Preferences (Settings window), persisted between launches.
    private static let defaults = UserDefaults.standard
    @Published var ollamaURL = defaults.string(forKey: "ollamaURL") ?? "http://127.0.0.1:11434" { didSet { Self.defaults.set(ollamaURL, forKey: "ollamaURL") } }
    @Published var ollamaModel = defaults.string(forKey: "ollamaModel") ?? "molmo3:4b" { didSet { Self.defaults.set(ollamaModel, forKey: "ollamaModel") } }
    @Published var deepSigma = defaults.object(forKey: "deepSigma") as? Float ?? 11.5 { didSet { Self.defaults.set(deepSigma, forKey: "deepSigma") } }
    @Published var protectRadius = defaults.object(forKey: "protectRadius") as? Double ?? 68.0 { didSet { Self.defaults.set(protectRadius, forKey: "protectRadius") } }
    @Published var deepBackground = defaults.object(forKey: "deepBackground") as? Bool ?? true { didSet { Self.defaults.set(deepBackground, forKey: "deepBackground") } }
    @Published var bitrate = defaults.object(forKey: "bitrate") as? Int ?? 35_000_000 { didSet { Self.defaults.set(bitrate, forKey: "bitrate") } }
    @Published private(set) var maskOverlay: PixelImage?
    let player = AVPlayer()
    private var displayPixels: PixelImage?
    private var processingTask: Task<Void, Never>?
    private var renderTask: Task<Void, Never>?
    private var operationTask: Task<Void, Never>?
    private var revision = UUID()
    private var renderRevision = UUID()
    var engineName: String { services.processor.name }
    var canExport: Bool { snapshot != nil && !processing && !working && !rendering }
    init(services: AppServices = AppServices()) { self.services = services }

    func openPanel() {
        guard !working else { return }
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.image, .movie]; panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }
    func open(_ url: URL) {
        guard !working else { return }
        cancelPreview(); player.pause(); playing = false; working = true; status = "Opening \(url.lastPathComponent)…"
        operationTask = Task { [self] in
            do {
                let services = services
                let loader = Task.detached { () -> (PixelImage, VideoSource?) in
                    if let image = try? services.images.read(url) { return (image, nil) }
                    let video = try await services.videos.open(url)
                    return (try await services.videos.frame(video, index: 0), video)
                }
                let loaded = try await withTaskCancellationHandler { try await loader.value } onCancel: { loader.cancel() }
                try Task.checkCancellation()
                fileURL = url; video = loaded.1; frameIndex = 0; spots = []
                player.replaceCurrentItem(with: loaded.1 == nil ? nil : AVPlayerItem(url: url))
                install(loaded.0); working = false; process()
            } catch { finish(error) }
        }
    }
    func paste() {
        guard !working, let data = NSPasteboard.general.data(forType: .tiff), let bitmap = NSBitmapImageRep(data: data), let cg = bitmap.cgImage else { return }
        do {
            cancelPreview(); player.pause(); playing = false; player.replaceCurrentItem(with: nil)
            fileURL = nil; video = nil; frameIndex = 0; spots = []; install(try PixelImage(cgImage: cg)); process()
        } catch { self.error = error.localizedDescription }
    }
    private func install(_ image: PixelImage) {
        original = image; originalCG = try? image.cgImage(); displayCG = originalCG; snapshot = nil; maskOverlay = nil
        probe = CGPoint(x: image.width / 2, y: image.height / 2)
        reference = services.analyzer.reference(in: image, x: image.width / 2, y: image.height / 2, halfBox: 12)
    }
    private func cancelPreview() {
        processingTask?.cancel(); renderTask?.cancel(); revision = UUID(); renderRevision = UUID(); processing = false; rendering = false
    }
    func process() {
        guard let original, !working else { return }
        cancelPreview(); processing = true; maskOverlay = nil; snapshot = nil
        let ticket = UUID(); revision = ticket
        let options = options, coordinator = services.coordinator
        status = "Processing with \(engineName)…"
        processingTask = Task {
            do {
                try await Task.sleep(nanoseconds: 120_000_000)
                let start = Date()
                let result = try await coordinator.analyze(original, options: options)
                guard revision == ticket, !Task.isCancelled else { return }
                snapshot = result; processing = false
                status = String(format: "%@ · %.0f ms · %d × %d", engineName, Date().timeIntervalSince(start) * 1000, original.width, original.height)
                render()
            } catch {
                guard revision == ticket else { return }
                processing = false
                if !(error is CancellationError) { self.error = error.localizedDescription; status = "Processing failed." }
            }
        }
    }
    func render() {
        guard let original, let snapshot else { return }
        renderTask?.cancel(); let ticket = UUID(); renderRevision = ticket; rendering = true
        let mode = mode, inspectCleaned = inspectCleaned, reference = reference, gain = gain, period = period, options = options, overlay = maskOverlay
        renderTask = Task {
            do {
                let pixels = try await services.coordinator.render(original, snapshot: snapshot, mode: mode, inspectCleaned: inspectCleaned, reference: reference, gain: gain, period: period, options: options, overlay: overlay)
                guard ticket == renderRevision, !Task.isCancelled else { return }
                displayPixels = pixels; displayCG = try pixels.cgImage(); rendering = false
            } catch { if ticket == renderRevision { rendering = false; if !(error is CancellationError) { self.error = error.localizedDescription } } }
        }
    }
    func sample(x: Int, y: Int) {
        guard let original else { return }
        probe = CGPoint(x: x, y: y); reference = services.analyzer.reference(in: original, x: x, y: y, halfBox: 12); render()
    }
    func addSpot() {
        guard original != nil, spots.count < 4 else { return }
        spots.append(InspectionSpot(name: "Spot \(spots.count + 1)", x: Int(probe.x), y: Int(probe.y), reference: reference, gain: gain))
    }
    func seek(_ index: Int) {
        guard let video, !working else { return }
        player.pause(); playing = false; cancelPreview(); working = true
        let index = max(0, min(video.frameCount - 1, index))
        operationTask = Task { [self] in
            do {
                let image = try await services.videos.frame(video, index: index)
                try Task.checkCancellation(); frameIndex = index; install(image); working = false; process()
            } catch { finish(error) }
        }
    }
    func togglePlayback() {
        guard let video else { return }
        if playing {
            player.pause(); playing = false
            let time = player.currentTime().seconds
            let index = video.frameTimes.indices.min(by: { abs(video.frameTimes[$0].seconds - time) < abs(video.frameTimes[$1].seconds - time) }) ?? frameIndex
            seek(index)
        } else {
            cancelPreview(); playing = true; player.seek(to: video.frameTimes[frameIndex], toleranceBefore: .zero, toleranceAfter: .zero); player.play()
        }
    }
    func cancel() { operationTask?.cancel(); cancelPreview(); player.pause(); playing = false; status = working ? "Cancelling…" : "Cancelled." }
    private func finish(_ error: Error) {
        working = false
        if error is CancellationError || (error as NSError).code == NSURLErrorCancelled { status = "Cancelled. Original files are unchanged." }
        else { self.error = error.localizedDescription; status = "Operation failed." }
    }
    func exportPNG(kind: String) {
        guard canExport, let original, let snapshot else { return }
        let panel = NSSavePanel(); panel.allowedContentTypes = [.png]; panel.nameFieldStringValue = "\(fileURL?.deletingPathExtension().lastPathComponent ?? "image")-\(kind).png"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let fileURL, url.standardizedFileURL.resolvingSymlinksInPath() == fileURL.standardizedFileURL.resolvingSymlinksInPath() { error = "Choose a different file to preserve the original."; return }
        do {
            let pixels: PixelImage
            if kind == "evidence" {
                let chosen = spots.isEmpty ? [InspectionSpot(name: "Selected region", x: Int(probe.x), y: Int(probe.y), reference: reference, gain: gain)] : spots
                let title = "\(fileURL?.lastPathComponent ?? "Pasted image")\(video == nil ? "" : " · Frame \(frameIndex)")"
                pixels = try services.evidence.panel(original: original, cleaned: snapshot.result.cleaned, spots: chosen, title: title)
            } else { pixels = kind == "cleaned" ? snapshot.result.cleaned : (displayPixels ?? original) }
            try services.images.writePNG(pixels, to: url); status = "Saved \(url.lastPathComponent)"
        } catch { self.error = error.localizedDescription }
    }
    func exportVideo() {
        guard let video, canExport else { return }
        let panel = NSSavePanel(); panel.allowedContentTypes = [.mpeg4Movie]; panel.nameFieldStringValue = "\(video.url.deletingPathExtension().lastPathComponent)-cleaned.mp4"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        player.pause(); playing = false; working = true; progress = 0
        let options = options, services = services, bitrate = bitrate, start = Date()
        status = "Exporting all frames with \(engineName)…"
        operationTask = Task { [self] in
            do {
                try await services.videos.export(video, to: url, processor: services.processor, options: options, bitrate: bitrate) { value in
                    Task { @MainActor [weak self] in self?.progress = value }
                }
                working = false; status = String(format: "Saved %@ · %.1f fps", url.lastPathComponent, Double(video.frameCount) / Date().timeIntervalSince(start))
            } catch { finish(error) }
        }
    }
    func checkOllama() {
        guard !working else { return }
        working = true
        operationTask = Task { [self] in
            do { status = try await client().status(model: ollamaModel); working = false } catch { finish(error) }
        }
    }
    private func client() throws -> OllamaClient {
        guard let url = URL(string: ollamaURL) else { throw BurnError.message("Invalid Ollama URL.") }
        return try OllamaClient(baseURL: url)
    }
    func deepClean() {
        guard canExport, let original, let snapshot else { return }
        working = true; status = "Preparing local AI analysis…"
        let services = services, sigma = deepSigma, radius = Int(protectRadius), includeBackground = deepBackground
        operationTask = Task { [self] in
            do {
                let grounding = try await client().ground(originalPNG: services.images.pngData(original), residualPNG: snapshot.result.residual.map { try services.images.pngData($0) }, model: ollamaModel) { message in
                    Task { @MainActor [weak self] in self?.status = message }
                }
                var strongOptions = options; strongOptions.radius = 48; strongOptions.passes = 3; strongOptions.lumaSigma = 7.5; strongOptions.chromaSigma = sigma; strongOptions.flattenBackground = includeBackground
                let strong = try await services.coordinator.analyze(original, options: strongOptions)
                try Task.checkCancellation()
                let hybrid = try services.masks.composite(original: original, gentle: snapshot.result.cleaned, strong: strong.result.cleaned, grounding: grounding, protectRadius: radius, includeBackground: includeBackground)
                self.snapshot = AnalysisSnapshot(result: ProcessingResult(cleaned: hybrid.cleaned, natural: snapshot.result.natural, residual: snapshot.result.residual), before: snapshot.before, after: services.analyzer.metrics(hybrid.cleaned))
                maskOverlay = hybrid.overlay; working = false; mode = .cleaned; render()
                status = String(format: "Local AI · %d masks · %d protected points · %.1f%% deep-cleaned", grounding.masks.count, grounding.protectPoints.count, hybrid.boostedPercent)
            } catch { finish(error) }
        }
    }
}
