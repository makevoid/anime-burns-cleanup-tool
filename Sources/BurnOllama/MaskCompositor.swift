import Foundation
import BurnCore

public struct HybridResult: Sendable {
    public let cleaned: PixelImage
    public let overlay: PixelImage
    public let boostedPercent: Double
}
public protocol MaskCompositing: Sendable {
    func composite(original: PixelImage, gentle: PixelImage, strong: PixelImage, grounding: Grounding, protectRadius: Int, includeBackground: Bool) throws -> HybridResult
}
public final class MaskCompositor: MaskCompositing {
    public init() {}
    public func composite(original: PixelImage, gentle: PixelImage, strong: PixelImage, grounding: Grounding, protectRadius: Int = 68, includeBackground: Bool = true) throws -> HybridResult {
        let w = original.width, h = original.height, n = original.count
        guard gentle.width == w, strong.width == w, gentle.height == h, strong.height == h else { throw BurnError.message("Mask composite dimensions do not match.") }
        let luma = (0..<n).map { ColorMath.ycc(original.rgb(at: $0)).x }
        var edges = [Bool](repeating: false, count: n), alpha = [Float](repeating: 0, count: n)
        if w > 2 && h > 2 {
            for y in 1..<(h - 1) { for x in 1..<(w - 1) {
                let i = y * w + x
                edges[i] = abs(luma[i + 1] - luma[i - 1]) + abs(luma[i + w] - luma[i - w]) > 20 || luma[i] < 42
            } }
        }
        for mask in grounding.masks {
            guard mask.width == w, mask.height == h, mask.pixels.count == n else { throw BurnError.message("Ollama returned a mask with different dimensions; refusing a misaligned cleanup.") }
            for i in 0..<n where mask.pixels[i] > 127 && !edges[i] { alpha[i] = 1 }
        }
        func neighbors(_ i: Int) -> [Int] {
            var result = [Int]()
            if i % w > 0 { result.append(i - 1) }; if i % w + 1 < w { result.append(i + 1) }
            if i >= w { result.append(i - w) }; if i + w < n { result.append(i + w) }
            return result
        }
        if includeBackground {
            var colors = [SIMD3<Float>]()
            for x in stride(from: 0, to: w, by: max(1, w / 64)) { colors += [original.rgb(at: x), original.rgb(at: (h - 1) * w + x)] }
            for y in stride(from: 0, to: h, by: max(1, h / 64)) { colors += [original.rgb(at: y * w), original.rgb(at: y * w + w - 1)] }
            let bg = SIMD3(colors.map(\.x).sorted()[colors.count / 2], colors.map(\.y).sorted()[colors.count / 2], colors.map(\.z).sorted()[colors.count / 2])
            var visited = [Bool](repeating: false, count: n), queue = [Int](), head = 0
            func push(_ i: Int) {
                guard !visited[i], !edges[i] else { return }
                visited[i] = true
                let d = original.rgb(at: i) - bg
                if abs(d.x) + abs(d.y) + abs(d.z) <= 48 { queue.append(i) }
            }
            for x in 0..<w { push(x); push((h - 1) * w + x) }
            for y in 0..<h { push(y * w); push(y * w + w - 1) }
            while head < queue.count { let i = queue[head]; head += 1; alpha[i] = 1; for j in neighbors(i) { push(j) } }
        }
        let radius = max(1, Int((Double(min(w, h)) * 0.16).rounded()))
        for point in grounding.boostPoints where point.x.isFinite && point.y.isFinite && point.x >= 0 && point.y >= 0 && point.x < Double(w) && point.y < Double(h) {
            let sx = Int(point.x), sy = Int(point.y), seed = sy * w + sx
            if edges[seed] { continue }
            let color = InspectionAnalyzer().reference(in: original, x: sx, y: sy, halfBox: 4)
            var visited = Set([seed]), queue = [seed], head = 0
            while head < queue.count {
                let i = queue[head]; head += 1
                let dx = i % w - sx, dy = i / w - sy, d2 = dx * dx + dy * dy
                let c = original.rgb(at: i) - color, difference = abs(c.x) + abs(c.y) + abs(c.z)
                if d2 > radius * radius || difference > 36 { continue }
                let weight = exp(-Float(d2) / (2 * pow(Float(radius) * 0.65, 2))) * exp(-difference * difference / 800)
                alpha[i] = max(alpha[i], weight)
                for j in neighbors(i) where !edges[j] && !visited.contains(j) { visited.insert(j); queue.append(j) }
            }
        }
        let before = alpha
        for point in grounding.protectPoints where point.x.isFinite && point.y.isFinite && point.x >= 0 && point.y >= 0 && point.x < Double(w) && point.y < Double(h) {
            let px = min(w - 1, Int(point.x.rounded())), py = min(h - 1, Int(point.y.rounded()))
            let faceRadius = max(12, min(1024, protectRadius))
            let r = luma[py * w + px] < 85 && edges[py * w + px] ? max(14, Int(Float(faceRadius) * 0.45)) : faceRadius
            for y in max(0, py - r)...min(h - 1, py + r) { for x in max(0, px - r)...min(w - 1, px + r) {
                let d2 = (x - px) * (x - px) + (y - py) * (y - py)
                if d2 <= r * r { alpha[y * w + x] *= max(0, 1 - exp(-Float(d2) / (2 * pow(Float(r) * 0.56, 2)))) }
            } }
        }
        var clean = gentle, overlay = original, boosted = 0
        for i in 0..<n {
            let a = alpha[i], shield = max(0, before[i] - a)
            if a > 0.15 { boosted += 1 }
            let c = gentle.rgb(at: i) * (1 - a) + strong.rgb(at: i) * a
            let diagnostic = original.rgb(at: i) * 0.42 + SIMD3(245 * a * 0.78, 235 * shield * 0.9, 190 * a * 0.65 + 110 * shield * 0.5)
            for ch in 0..<3 { clean.rgba[i * 4 + ch] = ColorMath.byte(c[ch]); overlay.rgba[i * 4 + ch] = ColorMath.byte(diagnostic[ch]) }
            clean.rgba[i * 4 + 3] = original.rgba[i * 4 + 3]; overlay.rgba[i * 4 + 3] = 255
        }
        return HybridResult(cleaned: clean, overlay: overlay, boostedPercent: Double(boosted) / Double(n) * 100)
    }
}
