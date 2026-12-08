import Foundation
import AVFoundation
import CoreVideo
import BurnCore

public struct VideoSource: @unchecked Sendable {
    public let url: URL
    public let asset: AVURLAsset
    public let frameTimes: [CMTime]
    public let duration: Double
    public let nominalFPS: Double
    public let width: Int
    public let height: Int
    public var frameCount: Int { frameTimes.count }
}

public protocol VideoFileServicing: Sendable {
    func open(_ url: URL) async throws -> VideoSource
    func frame(_ source: VideoSource, index: Int) async throws -> PixelImage
    func export(_ source: VideoSource, to url: URL, processor: any ImageProcessing, options: CleanupOptions, bitrate: Int,
                progress: @escaping @Sendable (Double) -> Void) async throws
}

public final class VideoFileService: VideoFileServicing {
    public init() {}
    public func open(_ url: URL) async throws -> VideoSource {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw BurnError.message("No supported video track. Convert unsupported codecs to MP4 or MOV first.") }
        let duration = try await asset.load(.duration)
        let size = try await track.load(.naturalSize), transform = try await track.load(.preferredTransform)
        let fps = try await track.load(.nominalFrameRate)
        guard duration.seconds.isFinite, duration.seconds > 0 else { throw BurnError.message("Video has no finite duration.") }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw BurnError.message("Cannot index video track.") }
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? BurnError.message("Cannot read video.") }
        defer { reader.cancelReading() }
        var times = [CMTime]()
        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            // Compressed readers also emit zero-sample edit/drain markers. Output PTS
            // applies the container edit list (raw PTS may include B-frame offsets).
            let time = CMSampleBufferGetOutputPresentationTimeStamp(sample)
            if CMSampleBufferGetNumSamples(sample) > 0, time.isNumeric,
               CMTimeCompare(time, .zero) >= 0, CMTimeCompare(time, duration) < 0 {
                let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[CFString: Any]]
                if attachments?.first?[kCMSampleAttachmentKey_DoNotDisplay] as? Bool != true { times.append(time) }
            }
        }
        if reader.status == .failed { throw reader.error ?? BurnError.message("Video indexing failed.") }
        times.sort { CMTimeCompare($0, $1) < 0 }
        guard !times.isEmpty else { throw BurnError.message("Video contains no frames.") }
        let display = size.applying(transform)
        return VideoSource(url: url, asset: asset, frameTimes: times, duration: duration.seconds, nominalFPS: Double(fps), width: Int(abs(display.width)), height: Int(abs(display.height)))
    }
    public func frame(_ source: VideoSource, index: Int) async throws -> PixelImage {
        guard source.frameTimes.indices.contains(index) else { throw BurnError.message("Frame index is outside the video.") }
        let generator = AVAssetImageGenerator(asset: source.asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero; generator.requestedTimeToleranceAfter = .zero
        let (image, _) = try await withTaskCancellationHandler {
            try await generator.image(at: source.frameTimes[index])
        } onCancel: { generator.cancelAllCGImageGeneration() }
        try Task.checkCancellation()
        return try PixelImage(cgImage: image)
    }
    public func export(_ source: VideoSource, to url: URL, processor: any ImageProcessing, options: CleanupOptions, bitrate: Int = 35_000_000,
                       progress: @escaping @Sendable (Double) -> Void) async throws {
        _ = try options.validated()
        guard source.url.standardizedFileURL.resolvingSymlinksInPath() != url.standardizedFileURL.resolvingSymlinksInPath() else { throw BurnError.message("Choose a different file to preserve the original video.") }
        guard let track = try await source.asset.loadTracks(withMediaType: .video).first else { throw BurnError.message("Missing video track.") }
        let size = try await track.load(.naturalSize), transform = try await track.load(.preferredTransform)
        let width = Int(size.width), height = Int(size.height)
        guard width > 0, height > 0, width % 2 == 0, height % 2 == 0 else { throw BurnError.message("H.264 export requires even video dimensions.") }
        // Isolate AVFoundation safe-save sidecars as well as the MP4. Cancelling a
        // writer can leave a .sb-* file; deleting our private directory contains it.
        // A save-panel grant covers the destination, not arbitrary sibling paths. Foundation
        // supplies a sandbox-accessible staging directory on the destination's volume so the
        // completed export can still be installed atomically.
        let temporaryDirectory = try FileManager.default.url(for: .itemReplacementDirectory,
                                                              in: .userDomainMask,
                                                              appropriateFor: url,
                                                              create: true)
        defer { try? FileManager.default.removeItem(at: temporaryDirectory) }
        let temporary = temporaryDirectory.appendingPathComponent("cleaned.mp4")
        let writer = try AVAssetWriter(outputURL: temporary, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                                       AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                                       AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: bitrate, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel]
        ])
        videoInput.expectsMediaDataInRealTime = false; videoInput.transform = transform
        guard writer.canAdd(videoInput) else { throw BurnError.message("H.264 encoder unavailable.") }
        writer.add(videoInput)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoInput, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:]
        ])
        let reader = try AVAssetReader(asset: source.asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw BurnError.message("Video decoder unavailable.") }
        reader.add(output)
        // Independent reader allows audio/video to be drained concurrently under encoder backpressure.
        var audioReader: AVAssetReader?, audioOutput: AVAssetReaderTrackOutput?, audioInput: AVAssetWriterInput?
        if let audio = try await source.asset.loadTracks(withMediaType: .audio).first {
            let formats = try await audio.load(.formatDescriptions)
            let format = formats.first
            let passthrough = format.map { CMFormatDescriptionGetMediaSubType($0) == kAudioFormatMPEG4AAC } ?? false
            let ar = try AVAssetReader(asset: source.asset)
            let ao = AVAssetReaderTrackOutput(track: audio, outputSettings: passthrough ? nil : [AVFormatIDKey: kAudioFormatLinearPCM])
            ao.alwaysCopiesSampleData = false
            let ai = AVAssetWriterInput(mediaType: .audio, outputSettings: passthrough ? nil : [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192000], sourceFormatHint: format)
            guard ar.canAdd(ao), writer.canAdd(ai) else { throw BurnError.message("Cannot preserve this audio track.") }
            ar.add(ao); writer.add(ai); audioReader = ar; audioOutput = ao; audioInput = ai
        }
        defer {
            reader.cancelReading(); audioReader?.cancelReading()
            if writer.status == .writing { writer.cancelWriting() }
        }
        guard writer.startWriting() else { throw writer.error ?? BurnError.message("Cannot start MP4 writer.") }
        writer.startSession(atSourceTime: .zero)
        guard reader.startReading() else { throw reader.error ?? BurnError.message("Cannot start decoder.") }
        if let ar = audioReader, !ar.startReading() { throw ar.error ?? BurnError.message("Cannot start audio reader.") }
        try await withThrowingTaskGroup(of: Void.self) { group in
            if let ar = audioReader, let ao = audioOutput, let ai = audioInput {
                group.addTask {
                    while let sample = ao.copyNextSampleBuffer() {
                        try await Self.waitUntilReady(ai, writer: writer)
                        guard ai.append(sample) else { throw writer.error ?? BurnError.message("Audio encoding failed.") }
                    }
                    if ar.status == .failed { throw ar.error ?? BurnError.message("Audio decoding failed.") }
                    ai.markAsFinished()
                }
            }
            group.addTask {
                var frameNumber = 0
                while let sample = output.copyNextSampleBuffer() {
                    try Task.checkCancellation()
                    try await Self.waitUntilReady(videoInput, writer: writer)
                    try autoreleasepool {
                        guard let buffer = CMSampleBufferGetImageBuffer(sample) else { throw BurnError.message("Decoder returned no frame.") }
                        let original = try Self.pixels(buffer)
                        let clean = try processor.process(original, options: options, buildMaps: false).cleaned
                        guard let pool = adaptor.pixelBufferPool else { throw BurnError.message("Encoder buffer pool unavailable.") }
                        var destination: CVPixelBuffer?
                        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &destination) == kCVReturnSuccess, let destination else { throw BurnError.message("Cannot allocate encoder frame.") }
                        try Self.fill(destination, image: clean)
                        guard adaptor.append(destination, withPresentationTime: CMSampleBufferGetOutputPresentationTimeStamp(sample)) else { throw writer.error ?? BurnError.message("Frame encoding failed.") }
                    }
                    frameNumber += 1
                    progress(min(0.99, Double(frameNumber) / Double(source.frameCount)))
                }
                if reader.status == .failed { throw reader.error ?? BurnError.message("Video decoding failed.") }
                videoInput.markAsFinished()
            }
            try await group.waitForAll()
        }
        try Task.checkCancellation()
        writer.endSession(atSourceTime: try await source.asset.load(.duration))
        await writer.finishWriting()
        try Task.checkCancellation()
        guard writer.status == .completed else { throw writer.error ?? BurnError.message("MP4 finalization failed.") }
        if FileManager.default.fileExists(atPath: url.path) { _ = try FileManager.default.replaceItemAt(url, withItemAt: temporary) }
        else { try FileManager.default.moveItem(at: temporary, to: url) }
        progress(1)
    }
    private static func waitUntilReady(_ input: AVAssetWriterInput, writer: AVAssetWriter) async throws {
        while !input.isReadyForMoreMediaData {
            try Task.checkCancellation()
            guard writer.status == .writing else { throw writer.error ?? BurnError.message("Encoder stopped.") }
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        try Task.checkCancellation()
    }
    private static func pixels(_ buffer: CVPixelBuffer) throws -> PixelImage {
        CVPixelBufferLockBaseAddress(buffer, .readOnly); defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer), stride = CVPixelBufferGetBytesPerRow(buffer)
        guard let base = CVPixelBufferGetBaseAddress(buffer)?.assumingMemoryBound(to: UInt8.self) else { throw BurnError.message("Unreadable video frame.") }
        var rgba = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h { for x in 0..<w {
            let s = y * stride + x * 4, d = (y * w + x) * 4
            rgba[d] = base[s + 2]; rgba[d + 1] = base[s + 1]; rgba[d + 2] = base[s]
        } }
        return try PixelImage(width: w, height: h, rgba: rgba)
    }
    private static func fill(_ buffer: CVPixelBuffer, image: PixelImage) throws {
        CVPixelBufferLockBaseAddress(buffer, []); defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer)?.assumingMemoryBound(to: UInt8.self) else { throw BurnError.message("Unwritable encoder frame.") }
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<image.height { for x in 0..<image.width {
            let s = (y * image.width + x) * 4, d = y * stride + x * 4
            base[d] = image.rgba[s + 2]; base[d + 1] = image.rgba[s + 1]; base[d + 2] = image.rgba[s]; base[d + 3] = 255
        } }
    }
}
