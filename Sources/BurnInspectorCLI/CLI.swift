import Foundation
import BurnCore
import BurnProcessing
import BurnMedia

@main
struct BurnInspectorCLI {
    static func main() async {
        do { try await run(Array(CommandLine.arguments.dropFirst())) }
        catch { FileHandle.standardError.write(Data("Error: \(error.localizedDescription)\n".utf8)); exit(1) }
    }
    static func run(_ args: [String]) async throws {
        guard args.count >= 3, ["image", "frame", "video", "demo"].contains(args[0]) else {
            print("""
            burn-inspector image INPUT OUTPUT.png [--cpu] [--passes N] [--radius N]
            burn-inspector frame INPUT.mp4 OUTPUT.png [--frame N] [--passes N]
            burn-inspector video INPUT.mp4 OUTPUT.mp4 [--passes N] [--radius N] [--bitrate N]
            burn-inspector demo INPUT.mp4 OUTPUT_DIRECTORY [--export-video]
            Metal is required by default; --cpu explicitly selects the reference processor.
            demo extracts three frames, saves original/cleaned/evidence PNGs and JSON timings.
            """); return
        }
        func number(_ key: String, default fallback: Int) throws -> Int {
            guard let i = args.firstIndex(of: key) else { return fallback }
            guard i + 1 < args.count, let value = Int(args[i + 1]) else { throw BurnError.message("Invalid \(key) value.") }; return value
        }
        let processor: any ImageProcessing = args.contains("--cpu") ? CPUImageProcessor() : try MetalImageProcessor()
        var options = CleanupOptions()
        options.passes = try number("--passes", default: 1); options.radius = try number("--radius", default: 32)
        _ = try options.validated()
        let input = URL(fileURLWithPath: args[1]), output = URL(fileURLWithPath: args[2])
        guard input.standardizedFileURL.resolvingSymlinksInPath() != output.standardizedFileURL.resolvingSymlinksInPath() else { throw BurnError.message("Input and output must differ.") }
        let images = ImageFileService(), videos = VideoFileService(), analyzer = InspectionAnalyzer()
        print("Engine: \(processor.name)")
        if args[0] == "image" || args[0] == "frame" {
            let image: PixelImage
            if args[0] == "image" { image = try images.read(input) }
            else { image = try await videos.frame(videos.open(input), index: number("--frame", default: 0)) }
            let start = Date(), result = try processor.process(image, options: options, buildMaps: false)
            let seconds = Date().timeIntervalSince(start)
            try images.writePNG(result.cleaned, to: output)
            print(String(format: "Processed %d × %d in %.1f ms", image.width, image.height, seconds * 1000)); return
        }
        let source = try await videos.open(input)
        if args[0] == "video" {
            let start = Date()
            try await videos.export(source, to: output, processor: processor, options: options, bitrate: number("--bitrate", default: 35_000_000)) { _ in }
            print(String(format: "Exported %d frames in %.2f s (%.2f fps)", source.frameCount, Date().timeIntervalSince(start), Double(source.frameCount) / Date().timeIntervalSince(start))); return
        }
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        var report: [String: Any] = ["input": input.lastPathComponent, "engine": processor.name, "width": source.width, "height": source.height, "frames": source.frameCount, "duration": source.duration, "passes": options.passes, "radius": options.radius]
        var samples = [[String: Any]]()
        for index in [0, source.frameCount / 2, max(0, source.frameCount - 2)] {
            let image = try await videos.frame(source, index: index)
            // Warm up the pipeline before timing repeated GPU-only cleanup.
            _ = try processor.process(image, options: options, buildMaps: false)
            let start = Date()
            for _ in 0..<5 { _ = try processor.process(image, options: options, buildMaps: false) }
            let elapsed = Date().timeIntervalSince(start) / 5
            let result = try processor.process(image, options: options, buildMaps: true)
            let before = analyzer.metrics(image), after = analyzer.metrics(result.cleaned)
            try images.writePNG(image, to: output.appendingPathComponent("frame-\(index)-original.png"))
            try images.writePNG(result.cleaned, to: output.appendingPathComponent("frame-\(index)-cleaned.png"))
            let spots = [(image.width / 3, image.height / 3), (image.width * 2 / 3, image.height / 2)].enumerated().map { i, p in
                InspectionSpot(name: "Region \(i + 1)", x: p.0, y: p.1, reference: analyzer.reference(in: image, x: p.0, y: p.1), gain: 15)
            }
            let panel = try EvidenceExporter().panel(original: image, cleaned: result.cleaned, spots: spots, title: "\(input.lastPathComponent) · Frame \(index)")
            try images.writePNG(panel, to: output.appendingPathComponent("frame-\(index)-evidence.png"))
            let item: [String: Any] = ["frame": index, "time": source.frameTimes[index].seconds, "gpuCleanupMilliseconds": elapsed * 1000, "stripeBefore": before.stripeScore, "stripeAfter": after.stripeScore, "chromaBefore": before.chromaStandardDeviation, "chromaAfter": after.chromaStandardDeviation, "sampledTilesBefore": before.sampledTiles, "sampledTilesAfter": after.sampledTiles]
            samples.append(item); print(String(format: "Frame %d: %.1f ms · stripe %.3f → %.3f", index, elapsed * 1000, before.stripeScore, after.stripeScore))
        }
        report["samples"] = samples
        if args.contains("--export-video") {
            print("Exporting all \(source.frameCount) frames…")
            let start = Date()
            try await videos.export(source, to: output.appendingPathComponent("cleaned.mp4"), processor: processor, options: options, bitrate: 35_000_000) { _ in }
            let elapsed = Date().timeIntervalSince(start)
            report["exportSeconds"] = elapsed; report["exportFPS"] = Double(source.frameCount) / elapsed
            print(String(format: "Export: %.2f s · %.2f fps · %.2f× realtime", elapsed, Double(source.frameCount) / elapsed, source.duration / elapsed))
        }
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: output.appendingPathComponent("report.json"), options: .atomic)
    }
}
