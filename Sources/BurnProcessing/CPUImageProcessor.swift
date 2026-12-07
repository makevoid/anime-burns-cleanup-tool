import Foundation
import BurnCore

/// Deterministic reference implementation, also used when Metal is unavailable.
public final class CPUImageProcessor: ImageProcessing {
    public let name = "Swift CPU"
    public init() {}
    public func process(_ image: PixelImage, options: CleanupOptions, buildMaps: Bool = true) throws -> ProcessingResult {
        let o = try options.validated()
        var current = image, natural: PixelImage?, residual: PixelImage?
        for pass in 0..<o.passes {
            try Task.checkCancellation()
            let result = try singlePass(current, o: o, dither: o.dither && pass == o.passes - 1, maps: buildMaps && pass == 0)
            current = result.cleaned
            if pass == 0 { natural = result.natural; residual = result.residual }
        }
        if o.flattenBackground { current = BackgroundFlattener().flatten(current, tolerance: o.backgroundTolerance) }
        return ProcessingResult(cleaned: current, natural: natural, residual: residual)
    }
    private func hash(_ x: Int, _ y: Int, _ channel: Int) -> Float {
        var h = UInt32(truncatingIfNeeded: x) &* 374761393 &+ UInt32(truncatingIfNeeded: y) &* 668265263 &+ UInt32(channel) &* 1442695041
        h = (h ^ (h >> 13)) &* 1274126177
        return Float(h ^ (h >> 16)) / 4294967296
    }
    private func reflect(_ p: Int, limit: Int) -> Int {
        let v = p < 0 ? -p : (p >= limit ? 2 * limit - 2 - p : p)
        return max(0, min(limit - 1, v))
    }
    private func singlePass(_ image: PixelImage, o: CleanupOptions, dither: Bool, maps: Bool) throws -> ProcessingResult {
        let w = image.width, h = image.height
        let ycc = (0..<image.count).map { ColorMath.ycc(image.rgb(at: $0)) }
        var clean = image, natural = maps ? image : nil, residual = maps ? image : nil
        let invL: Float = 1 / (2 * o.lumaSigma * o.lumaSigma), invC: Float = 1 / (2 * o.chromaSigma * o.chromaSigma)
        let invS: Float = 1 / (2 * pow(Float(o.radius) * 0.7, 2))
        let offsets = Array(stride(from: -o.radius, through: o.radius, by: o.stride))
        let weights = offsets.flatMap { dy in offsets.map { dx in exp(-Float(dx * dx + dy * dy) * invS) } }
        for y in 0..<h {
            try Task.checkCancellation()
            for x in 0..<w {
                let i = y * w + x, center = ycc[i]
                var minY: Float = 255, maxY: Float = 0, smooth = SIMD3<Float>.zero
                for dy in -1...1 {
                    for dx in -1...1 {
                        let c = ycc[max(0, min(h - 1, y + dy)) * w + max(0, min(w - 1, x + dx))]
                        minY = min(minY, c.x); maxY = max(maxY, c.x)
                        if maps { smooth += c * Float((dx == 0 ? 2 : 1) * (dy == 0 ? 2 : 1)) / 16 }
                    }
                }
                let edge = max(0, min(1, (maxY - minY - 8) / 10))
                var sum = SIMD3<Float>.zero, weight: Float = 0
                for (iy, dy) in offsets.enumerated() {
                    for (ix, dx) in offsets.enumerated() {
                        let c = ycc[reflect(y + dy, limit: h) * w + reflect(x + dx, limit: w)], d = c - center
                        let exponent = -d.x * d.x * invL - (d.y * d.y + d.z * d.z) * invC
                        if exponent > -14 {
                            let wt = weights[iy * offsets.count + ix] * exp(exponent)
                            sum += c * wt; weight += wt
                        }
                    }
                }
                let base = weight > 1e-8 ? sum / weight : center
                var rgb = ColorMath.rgb(base * (1 - edge) + center * edge)
                if dither && edge < 0.5 {
                    for ch in 0..<3 { rgb[ch] += (hash(x, y, ch) - hash(x, y, ch + 3)) * 0.45 }
                }
                for ch in 0..<3 { clean.rgba[i * 4 + ch] = ColorMath.byte(rgb[ch]) }
                if maps {
                    let res = smooth - base
                    let boost = ColorMath.rgb(base + res * SIMD3(o.lumaBoost, o.chromaBoost, o.chromaBoost))
                    let normalized = ColorMath.rgb(SIMD3(128 + (center.x - 128) * 0.18 + res.x * o.lumaBoost * 1.15,
                                                         128 + res.y * o.chromaBoost * 1.15, 128 + res.z * o.chromaBoost * 1.15))
                    for ch in 0..<3 { natural!.rgba[i * 4 + ch] = ColorMath.byte(boost[ch]); residual!.rgba[i * 4 + ch] = ColorMath.byte(normalized[ch]) }
                }
            }
        }
        return ProcessingResult(cleaned: clean, natural: natural, residual: residual)
    }
}
