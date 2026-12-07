import XCTest
import AVFoundation
import BurnCore
import BurnMedia
import BurnProcessing

final class VideoTests: XCTestCase {
    private func fixture(at url: URL) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64, AVVideoHeightKey: 48, AVVideoCompressionPropertiesKey: [AVVideoAllowFrameReorderingKey: false]])
        input.transform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 48, ty: 0)
        let adapter = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 64, kCVPixelBufferHeightKey as String: 48])
        writer.add(input); XCTAssertTrue(writer.startWriting()); writer.startSession(atSourceTime: .zero)
        for (index, milliseconds) in [0, 40, 120, 160, 280, 320].enumerated() {
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 1_000_000) }
            var buffer: CVPixelBuffer?
            XCTAssertEqual(CVPixelBufferPoolCreatePixelBuffer(nil, adapter.pixelBufferPool!, &buffer), kCVReturnSuccess)
            let pixel = buffer!
            CVPixelBufferLockBaseAddress(pixel, [])
            let bytes = CVPixelBufferGetBaseAddress(pixel)!.assumingMemoryBound(to: UInt8.self), stride = CVPixelBufferGetBytesPerRow(pixel)
            for y in 0..<48 { for x in 0..<64 {
                let i = y * stride + x * 4
                bytes[i] = UInt8(150 + index); bytes[i + 1] = UInt8(180 + index); bytes[i + 2] = UInt8(220 + index); bytes[i + 3] = 255
            } }
            CVPixelBufferUnlockBaseAddress(pixel, [])
            XCTAssertTrue(adapter.append(pixel, withPresentationTime: CMTime(value: Int64(milliseconds), timescale: 1000)))
        }
        input.markAsFinished(); writer.endSession(atSourceTime: CMTime(value: 400, timescale: 1000)); await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)
    }
    func testVariableFrameTimingOrientationAndExport() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("input.mp4"), output = directory.appendingPathComponent("output.mp4")
        try await fixture(at: input)
        let service = VideoFileService(), source = try await service.open(input)
        XCTAssertEqual(source.frameCount, 6); XCTAssertEqual(source.width, 48); XCTAssertEqual(source.height, 64)
        let frame = try await service.frame(source, index: 2)
        XCTAssertEqual(frame.width, 48); XCTAssertEqual(frame.height, 64)
        let processor = try MetalImageProcessor()
        try await service.export(source, to: output, processor: processor, options: CleanupOptions(), bitrate: 2_000_000) { _ in }
        let clean = try await service.open(output)
        XCTAssertEqual(clean.frameCount, 6); XCTAssertEqual(clean.width, 48); XCTAssertEqual(clean.height, 64)
        XCTAssertEqual(clean.duration, source.duration, accuracy: 0.002)
        for (a, b) in zip(source.frameTimes, clean.frameTimes) { XCTAssertEqual(a.seconds, b.seconds, accuracy: 0.001) }
        _ = try await service.frame(clean, index: 5)
        // Existing output is replaced only after a successful, complete export.
        try await service.export(source, to: output, processor: processor, options: CleanupOptions(), bitrate: 2_000_000) { _ in }
        let replaced = try await service.open(output)
        XCTAssertEqual(replaced.frameCount, 6)
        do { try await service.export(source, to: input, processor: processor, options: CleanupOptions(), bitrate: 2_000_000) { _ in }; XCTFail("Must preserve original") } catch {}
        let marker = directory.appendingPathComponent("cancelled.mp4")
        let sentinel = Data("existing file".utf8); try sentinel.write(to: marker)
        do {
            try await service.export(source, to: marker, processor: processor, options: CleanupOptions(), bitrate: 2_000_000) { progress in
                if progress > 0 { withUnsafeCurrentTask { $0?.cancel() } }
            }
            XCTFail("Expected cancellation after the first encoded frame")
        } catch is CancellationError {} catch { XCTFail("\(error)") }
        let remaining = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        XCTAssertFalse(remaining.contains { $0.hasPrefix(".burn-") }, "Unexpected files: \(remaining)")
        XCTAssertEqual(try Data(contentsOf: marker), sentinel)
    }
}
