import XCTest
import BurnCore
import BurnProcessing
import BurnMedia
import BurnOllama

final class ProcessingTests: XCTestCase {
    private func striped(width: Int = 96, height: Int = 96) throws -> PixelImage {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            let wave = sin(2 * Double.pi * Double(y) / 18) * 2
            for x in 0..<width {
                let c: [UInt8] = (x == 48 || x == 49) ? [20, 18, 24] : [UInt8((239 + wave).rounded()), UInt8((189 - wave).rounded()), UInt8((166 - wave * 0.5).rounded())]
                for ch in 0..<3 { bytes[(y * width + x) * 4 + ch] = c[ch] }
            }
        }
        return try PixelImage(width: width, height: height, rgba: bytes)
    }
    func testCPUAndMetalRemoveStripesPreservingLinesAndAlpha() throws {
        let source = try striped(), analyzer = InspectionAnalyzer()
        var options = CleanupOptions(); options.radius = 28; options.stride = 3; options.dither = false
        let cpu = try CPUImageProcessor().process(source, options: options, buildMaps: true)
        let gpu = try MetalImageProcessor().process(source, options: options, buildMaps: true)
        for result in [cpu, gpu] {
            XCTAssertGreaterThan(analyzer.metrics(source).stripeScore, 1.5)
            XCTAssertLessThan(analyzer.metrics(result.cleaned).stripeScore, analyzer.metrics(source).stripeScore * 0.25)
            for y in 0..<source.height {
                XCTAssertEqual(result.cleaned.rgb(at: y * source.width + 48), SIMD3(20, 18, 24))
            }
            XCTAssertNotNil(result.natural); XCTAssertNotNil(result.residual)
            for i in 0..<source.count { XCTAssertEqual(result.cleaned.rgba[i * 4 + 3], source.rgba[i * 4 + 3]) }
        }
        let delta = zip(cpu.cleaned.rgba, gpu.cleaned.rgba).map { abs(Int($0) - Int($1)) }.max()!
        XCTAssertLessThanOrEqual(delta, 1, "CPU/Metal should agree within quantization rounding")
        for pair in [(cpu.natural!, gpu.natural!), (cpu.residual!, gpu.residual!)] {
            XCTAssertLessThanOrEqual(zip(pair.0.rgba, pair.1.rgba).map { abs(Int($0) - Int($1)) }.max()!, 1)
        }
    }
    func testMultiplePassesDitherAndSmallImages() throws {
        let source = try striped()
        var options = CleanupOptions(); options.passes = 3
        let cpu = try CPUImageProcessor().process(source, options: options, buildMaps: false)
        let gpu = try MetalImageProcessor().process(source, options: options, buildMaps: false)
        XCTAssertNil(cpu.natural); XCTAssertNil(gpu.residual)
        XCTAssertLessThan(InspectionAnalyzer().metrics(gpu.cleaned).stripeScore, InspectionAnalyzer().metrics(source).stripeScore)
        XCTAssertLessThanOrEqual(zip(cpu.cleaned.rgba, gpu.cleaned.rgba).map { abs(Int($0) - Int($1)) }.max()!, 1)
        let tiny = try PixelImage(width: 1, height: 1, rgba: [100, 150, 200, 79])
        XCTAssertEqual(try MetalImageProcessor().process(tiny, options: options, buildMaps: true).cleaned, tiny)
        XCTAssertEqual(try CPUImageProcessor().process(tiny, options: options, buildMaps: true).cleaned, tiny)
    }
    func testLevelsSineAndReferenceBounds() throws {
        let image = try PixelImage(width: 2, height: 1, rgba: [240, 188, 166, 80, 238, 190, 166, 255])
        let analyzer = InspectionAnalyzer()
        let result = analyzer.levels(image, reference: SIMD3(239, 189, 166), gain: 15)
        XCTAssertEqual(result.rgba, [143, 113, 128, 80, 113, 143, 128, 255])
        XCTAssertEqual(analyzer.reference(in: image, x: -999, y: 999), SIMD3(240, 190, 166))
        XCTAssertEqual(analyzer.sine(image).rgba[3], 80)
        XCTAssertEqual(analyzer.metrics(image).sampledTiles, 0)
    }
    func testBackgroundFlatteningPreservesSubjectAndFeather() throws {
        var bytes = [UInt8](repeating: 255, count: 40 * 40 * 4)
        for y in 0..<40 { for x in 0..<40 {
            let c: [UInt8] = (20...30).contains(x) && (10...30).contains(y) ? [35, 36, 48] : ((10...15).contains(x) ? [189, 190, 199] : [191, 186, 188])
            for ch in 0..<3 { bytes[(y * 40 + x) * 4 + ch] = c[ch] }
        } }
        let source = try PixelImage(width: 40, height: 40, rgba: bytes)
        let result = BackgroundFlattener().flatten(source, tolerance: 15)
        XCTAssertEqual(result.rgb(at: 20 * 40 + 12), result.rgb(at: 20 * 40 + 4))
        XCTAssertEqual(result.rgb(at: 20 * 40 + 25), SIMD3(35, 36, 48))
    }
    func testImageRoundTripAndEvidence() throws {
        let image = try striped(), service = ImageFileService()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("roundtrip.png")
        try service.writePNG(image, to: url)
        XCTAssertEqual(try service.read(url), image, "ImageIO must preserve pixel orientation and 8-bit sRGB values")
        let spot = InspectionSpot(name: "Test", x: 40, y: 40, reference: SIMD3(239, 189, 166), gain: 15)
        let panel = try EvidenceExporter().panel(original: image, cleaned: image, spots: [spot], title: "Test")
        XCTAssertEqual(panel.width, 96 * 4 + 16 * 5)
        XCTAssertEqual(panel.height, 64 + 96 + 32 + 16 + 16)
        XCTAssertFalse(try service.pngData(panel).isEmpty)
    }
    func testInvalidOptionsAndCancellation() async throws {
        var invalid = CleanupOptions(); invalid.stride = 0
        XCTAssertThrowsError(try CPUImageProcessor().process(striped(), options: invalid, buildMaps: false))
        invalid = CleanupOptions(); invalid.lumaSigma = .nan
        XCTAssertThrowsError(try MetalImageProcessor().process(striped(), options: invalid, buildMaps: false))
        let source = try striped()
        let task = Task { try await Task.sleep(nanoseconds: 100_000_000); return try CPUImageProcessor().process(source, options: CleanupOptions(), buildMaps: false) }
        task.cancel()
        do { _ = try await task.value; XCTFail("Expected cancellation") } catch is CancellationError {} catch { XCTFail("\(error)") }
    }
}
