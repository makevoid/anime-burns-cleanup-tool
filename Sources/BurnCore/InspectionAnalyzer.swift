import Foundation

public protocol InspectionAnalyzing: Sendable {
    func reference(in image: PixelImage, x: Int, y: Int, halfBox: Int) -> SIMD3<Float>
    func levels(_ image: PixelImage, reference: SIMD3<Float>, gain: Float) -> PixelImage
    func sine(_ image: PixelImage, period: Float) -> PixelImage
    func metrics(_ image: PixelImage) -> BurnMetrics
}

public final class InspectionAnalyzer: InspectionAnalyzing {
    public init() {}
    public func reference(in image: PixelImage, x: Int, y: Int, halfBox: Int = 12) -> SIMD3<Float> {
        let cx = max(0, min(image.width - 1, x)), cy = max(0, min(image.height - 1, y))
        let center = image.rgb(at: cy * image.width + cx)
        var channels = [[Float]](repeating: [], count: 3)
        for yy in max(0, cy - halfBox)...min(image.height - 1, cy + halfBox) {
            for xx in max(0, cx - halfBox)...min(image.width - 1, cx + halfBox) {
                let c = image.rgb(at: yy * image.width + xx), d = c - center
                if abs(d.x) < 18 && abs(d.y) < 18 && abs(d.z) < 18 {
                    for ch in 0..<3 { channels[ch].append(c[ch]) }
                }
            }
        }
        guard !channels[0].isEmpty else { return center }
        return SIMD3(channels[0].sorted()[channels[0].count / 2], channels[1].sorted()[channels[1].count / 2], channels[2].sorted()[channels[2].count / 2])
    }
    public func levels(_ image: PixelImage, reference: SIMD3<Float>, gain: Float = 15) -> PixelImage {
        var output = image
        for i in 0..<image.count {
            let c = (image.rgb(at: i) - reference) * gain + SIMD3<Float>(repeating: 128)
            for ch in 0..<3 { output.rgba[i * 4 + ch] = ColorMath.byte(c[ch]) }
        }
        return output
    }
    public func sine(_ image: PixelImage, period: Float = 10) -> PixelImage {
        var output = image
        for i in 0..<image.count {
            let value = ColorMath.byte((sin(ColorMath.ycc(image.rgb(at: i)).x * 2 * .pi / max(2, period)) * 0.5 + 0.5) * 255)
            for ch in 0..<3 { output.rgba[i * 4 + ch] = value }
        }
        return output
    }
    public func metrics(_ image: PixelImage) -> BurnMetrics {
        var chroma = 0.0, energy = 0.0, tiles = 0
        let tile = 24
        guard image.width > tile, image.height > tile else {
            return BurnMetrics(chromaStandardDeviation: 0, stripeScore: 0, sampledTiles: 0)
        }
        for ty in stride(from: 0, to: image.height - tile, by: tile) {
            for tx in stride(from: 0, to: image.width - tile, by: tile) {
                var minY = 255.0, maxY = 0.0, rgSum = 0.0, rg2 = 0.0, bgSum = 0.0, bg2 = 0.0
                var rows = [Double](repeating: 0, count: tile)
                var opaque = true
                for dy in 0..<tile {
                    for dx in 0..<tile {
                        let i = (ty + dy) * image.width + tx + dx
                        let rgb = image.rgb(at: i), lum = Double(ColorMath.ycc(rgb).x)
                        opaque = opaque && image.rgba[i * 4 + 3] == 255
                        minY = min(minY, lum); maxY = max(maxY, lum)
                        let rg = Double(rgb.x - rgb.y), bg = Double(rgb.z - rgb.y)
                        rgSum += rg; rg2 += rg * rg; bgSum += bg; bg2 += bg * bg; rows[dy] += rg / Double(tile)
                    }
                }
                if opaque && maxY - minY < 9 {
                    let n = Double(tile * tile)
                    chroma += sqrt(max(0, rg2 / n - pow(rgSum / n, 2)) + max(0, bg2 / n - pow(bgSum / n, 2)))
                    var osc = 0.0
                    for dy in 0..<(tile - 8) { osc += pow(rows[dy + 8] - rows[dy], 2) }
                    energy += sqrt(osc / Double(tile - 8)); tiles += 1
                }
            }
        }
        return BurnMetrics(chromaStandardDeviation: chroma / Double(max(1, tiles)), stripeScore: energy / Double(max(1, tiles)), sampledTiles: tiles)
    }
}
