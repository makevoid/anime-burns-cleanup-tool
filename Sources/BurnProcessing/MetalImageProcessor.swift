import Foundation
import Metal
import BurnCore

/// Immutable pipeline and a thread-safe Metal command queue. Each request owns its buffers.
public final class MetalImageProcessor: ImageProcessing, @unchecked Sendable {
    public let name: String
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLComputePipelineState
    private struct Parameters {
        var width, height, count: UInt32
        var radius, stride: Int32
        var dither, maps: UInt32
        var invL, invC, invS, lumaBoost, chromaBoost: Float
    }
    public init() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw BurnError.message("Metal is unavailable on this Mac.")
        }
        guard let url = Bundle.module.url(forResource: "Bilateral", withExtension: "metal"),
              let function = try device.makeLibrary(source: String(contentsOf: url, encoding: .utf8), options: nil).makeFunction(name: "bilateral") else {
            throw BurnError.message("Metal processing resource is missing.")
        }
        self.device = device; self.queue = queue
        pipeline = try device.makeComputePipelineState(function: function)
        name = "Metal · \(device.name)"
    }
    public func process(_ image: PixelImage, options: CleanupOptions, buildMaps: Bool = true) throws -> ProcessingResult {
        let o = try options.validated(), length = image.rgba.count
        guard length <= device.maxBufferLength else { throw BurnError.message("Image exceeds this GPU's buffer limit.") }
        guard var input = image.rgba.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: length, options: .storageModeShared) }),
              var output = device.makeBuffer(length: length, options: .storageModeShared),
              let boost = device.makeBuffer(length: buildMaps ? length : 4, options: .storageModeShared),
              let map = device.makeBuffer(length: buildMaps ? length : 4, options: .storageModeShared) else {
            throw BurnError.message("Not enough memory for GPU processing.")
        }
        for pass in 0..<o.passes {
            try Task.checkCancellation()
            guard let command = queue.makeCommandBuffer(), let encoder = command.makeComputeCommandEncoder() else { throw BurnError.message("Cannot start Metal command.") }
            var p = Parameters(width: UInt32(image.width), height: UInt32(image.height), count: UInt32(image.count),
                               radius: Int32(o.radius), stride: Int32(o.stride), dither: o.dither && pass == o.passes - 1 ? 1 : 0,
                               maps: buildMaps && pass == 0 ? 1 : 0, invL: 1 / (2 * o.lumaSigma * o.lumaSigma),
                               invC: 1 / (2 * o.chromaSigma * o.chromaSigma), invS: 1 / (2 * pow(Float(o.radius) * 0.7, 2)),
                               lumaBoost: o.lumaBoost, chromaBoost: o.chromaBoost)
            encoder.setComputePipelineState(pipeline)
            for (index, buffer) in [input, output, boost, map].enumerated() { encoder.setBuffer(buffer, offset: 0, index: index) }
            encoder.setBytes(&p, length: MemoryLayout<Parameters>.stride, index: 4)
            encoder.dispatchThreads(MTLSize(width: image.count, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: min(128, pipeline.maxTotalThreadsPerThreadgroup), height: 1, depth: 1))
            encoder.endEncoding(); command.commit(); command.waitUntilCompleted()
            if let error = command.error { throw error }
            swap(&input, &output)
        }
        try Task.checkCancellation()
        func pixels(_ buffer: MTLBuffer) throws -> PixelImage {
            try PixelImage(width: image.width, height: image.height, rgba: Array(UnsafeBufferPointer(start: buffer.contents().assumingMemoryBound(to: UInt8.self), count: length)))
        }
        var cleaned = try pixels(input)
        if o.flattenBackground { cleaned = BackgroundFlattener().flatten(cleaned, tolerance: o.backgroundTolerance) }
        return try ProcessingResult(cleaned: cleaned, natural: buildMaps ? pixels(boost) : nil, residual: buildMaps ? pixels(map) : nil)
    }
}

public enum ProcessorFactory {
    public static func makeDefault() -> any ImageProcessing { (try? MetalImageProcessor()) ?? CPUImageProcessor() }
}
