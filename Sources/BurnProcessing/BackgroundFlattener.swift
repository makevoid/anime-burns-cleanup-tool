import BurnCore

public final class BackgroundFlattener: Sendable {
    public init() {}
    public func flatten(_ image: PixelImage, tolerance: Int) -> PixelImage {
        let w = image.width, h = image.height, analyzer = InspectionAnalyzer()
        let corners = [(8, 8), (w - 9, 8), (w - 9, h - 9)].map { analyzer.reference(in: image, x: $0.0, y: $0.1, halfBox: 6) }
        let bg = SIMD3((corners.map(\.x).sorted())[1], (corners.map(\.y).sorted())[1], (corners.map(\.z).sorted())[1])
        var visited = [Bool](repeating: false, count: image.count), queue = [Int]()
        func push(_ i: Int) {
            guard !visited[i] else { return }
            let d = image.rgb(at: i) - bg
            if abs(d.x) <= Float(tolerance) && abs(d.y) <= Float(tolerance) && abs(d.z) <= Float(tolerance) {
                visited[i] = true; queue.append(i)
            }
        }
        for x in 0..<w { push(x); push((h - 1) * w + x) }
        for y in 0..<h { push(y * w); push(y * w + w - 1) }
        var head = 0
        while head < queue.count {
            let i = queue[head]; head += 1
            let x = i % w, y = i / w
            if x > 0 { push(i - 1) }; if x + 1 < w { push(i + 1) }
            if y > 0 { push(i - w) }; if y + 1 < h { push(i + w) }
        }
        var output = image
        for i in queue {
            let x = i % w, y = i / w
            if (x > 0 && !visited[i - 1]) || (x + 1 < w && !visited[i + 1]) || (y > 0 && !visited[i - w]) || (y + 1 < h && !visited[i + w]) { continue }
            for ch in 0..<3 { output.rgba[i * 4 + ch] = ColorMath.byte(bg[ch]) }
        }
        return output
    }
}
